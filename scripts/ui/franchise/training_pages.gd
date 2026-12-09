class_name TrainingPages
extends RefCounted
## TrainingPages: functions split out of franchise_pages.gd unchanged (see that file). `pages` is the original object.

## How many times faster the training-results XP bars play than the original timings (end values are unchanged).
const XP_ANIM_SPEED := 2.5

var pages: FranchisePages

## What `s` would get at `intensity` this week: XP, end-of-week fatigue, injury chance and the level-ups that XP brings.
func _train_calc(ctx: Dictionary, s: Soldier, intensity: StringName) -> Dictionary:
	var team: Team = ctx["team"]
	var green := team.green_team.has(s)
	var played: bool = ctx["plays"] and not green and ctx["starters"].has(s)
	var bye: bool = not ctx["plays"]
	var xp := Training.projected_xp(team, s, intensity)
	var x := s.xp + xp
	var need := Progression.xp_to_next(s)
	var levels := 0
	while x >= need:
		x -= need
		levels += 1
	return {
		"xp": xp,
		"fat": Conditioning.projected_fatigue(s, intensity, played, bye),
		"risk": 0.0 if green else Conditioning.projected_injury_chance(s, intensity, played, bye, Facilities.medical_rating(team, s.stats[Stats.INJURY])),
		"levels": levels,
		"xp_after": x,
		"next_max": need,
	}


## Should this soldier rest? Worn out already, or Normal training would leave him exhausted or likely to get hurt.
func _train_rest_advised(ctx: Dictionary, s: Soldier) -> bool:
	if s.is_injured():
		return false
	var normal := _train_calc(ctx, s, Soldier.INTENSITY_NORMAL)
	return s.fatigue >= 65.0 or float(normal["fat"]) >= 75.0 or float(normal["risk"]) >= 0.04


## A bar that shows `cur` solid and the move towards `proj` as a lighter extension (or a lighter remainder when it falls).
## Pass max_value for the scale; `ticks` are 0..1 marks drawn across it.
func _train_dual_bar(ticks: Array = []) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(150, 14)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for key in [&"back", &"front"]:
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.set_anchors_preset(Control.PRESET_FULL_RECT)
		bar.add_theme_stylebox_override("background", UiKit.flat(UiKit.LINE if key == &"back" else Color.TRANSPARENT, 4))
		var fill := UiKit.flat(UiKit.INFO, 4)
		fill.content_margin_top = 0
		fill.content_margin_bottom = 0
		bar.add_theme_stylebox_override("fill", fill)
		c.add_child(bar)
		c.set_meta(key, bar)
		c.set_meta(String(key) + "_fill", fill)
	for t in ticks:
		var tick := ColorRect.new()
		tick.color = Color(0, 0, 0, 0.55)
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tick.anchor_left = float(t)
		tick.anchor_right = float(t)
		tick.anchor_bottom = 1.0
		tick.offset_left = -1
		tick.offset_right = 1
		c.add_child(tick)
	return c


## Points a dual bar at cur -> proj. The lower value is the solid bar, the higher the lighter one behind it.
func _train_set_dual(c: Control, max_value: float, cur: float, proj: float, color_of: Callable, animate: bool) -> void:
	var lo := minf(cur, proj)
	var hi := maxf(cur, proj)
	var back: ProgressBar = c.get_meta(&"back")
	var front: ProgressBar = c.get_meta(&"front")
	back.max_value = max_value
	front.max_value = max_value
	(c.get_meta("back_fill") as StyleBoxFlat).bg_color = Color(color_of.call(hi), 0.5)
	(c.get_meta("front_fill") as StyleBoxFlat).bg_color = color_of.call(lo)
	for pair in [[back, hi], [front, lo]]:
		var bar: ProgressBar = pair[0]
		if animate and not Fx.is_reduced() and bar.is_inside_tree():
			bar.create_tween().tween_property(bar, "value", float(pair[1]), 0.28 / XP_ANIM_SPEED).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		else:
			bar.value = float(pair[1])


func _training_row(ctx: Dictionary, s: Soldier, delay: float) -> Control:
	var team: Team = ctx["team"]
	var panel := PanelContainer.new()
	var r := {"s": s, "ctx": ctx, "panel": panel, "advised": false, "last": &""}
	var h := pages._row(12)
	panel.add_child(h)
	h.add_child(Portrait.new(s, 44, team.color, team))

	# Who he is (full name and the traits that drive training live in the tooltip).
	var who := pages._vbox(0)
	who.custom_minimum_size.x = 230
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var nm := UiKit.label(s.callsign.to_upper() if s.callsign != "" else s.last_name.to_upper(), 20, Color.WHITE)
	nm.clip_text = true
	who.add_child(nm)
	var line3 := UiKit.label("%s  ·  %s  ·  AGE %d" % [pages._slot_tag(team, s), Scheme.ROLE_NAMES[Scheme.best_role(s.stats)].to_upper(), s.age], 14, UiKit.TEXT)
	line3.clip_text = true
	who.add_child(line3)
	who.mouse_filter = Control.MOUSE_FILTER_PASS
	who.tooltip_text = "%s\nEND %d  ·  INJ %d  ·  XP× %.2f  ·  SP %d\nEndurance shrinks fatigue gain. Injury rating lowers injury chance. XP× is his development rate (age and dev trait). SP = banked skill points." % [
		s.full_name(), s.stats[Stats.ENDURANCE], s.stats[Stats.INJURY], Progression.xp_multiplier(s), s.skill_points]
	h.add_child(who)

	# OVR and potential.
	var op := pages._vbox(0)
	op.custom_minimum_size.x = 84
	op.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var role := pages._row_role(team, s)
	var ovr := pages._row_ovr(team, s)
	op.add_child(pages._ovr_cell(ovr, s.morale_ovr_delta(role), 84, 22))
	op.add_child(pages._pot_cell(s, 84, 15, 7.0))
	h.add_child(op)

	# XP column: where he is, what this week adds, and what is left to the next level.
	var xcol := pages._vbox(2)
	xcol.custom_minimum_size.x = 170
	xcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	xcol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var xtop := pages._row(8)
	r["xp_now"] = UiKit.label("", 14, UiKit.MUTED)
	r["xp_now"].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	xtop.add_child(r["xp_now"])
	r["xp_gain"] = UiKit.label("", 17, UiKit.INFO)
	xtop.add_child(r["xp_gain"])
	xcol.add_child(xtop)
	r["xp_bar"] = _train_dual_bar()
	xcol.add_child(r["xp_bar"])
	r["xp_after"] = UiKit.label("", 14, UiKit.MUTED)
	r["xp_after"].clip_text = true
	r["xp_after"].visible = false  # "N to next level" is redundant with the XP line and bar
	xcol.add_child(r["xp_after"])
	h.add_child(xcol)

	# Fatigue column: now -> after this week, with the 50 / 75 thresholds marked on the bar.
	var fcol := pages._vbox(2)
	fcol.custom_minimum_size.x = 170
	fcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fcol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ftop := pages._row(8)
	r["fat_now"] = UiKit.label("", 14, UiKit.MUTED)
	r["fat_now"].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ftop.add_child(r["fat_now"])
	r["fat_after"] = UiKit.label("", 17, UiKit.TEXT)
	ftop.add_child(r["fat_after"])
	fcol.add_child(ftop)
	r["fat_bar"] = _train_dual_bar([0.5, 0.75])
	fcol.add_child(r["fat_bar"])
	r["fat_note"] = UiKit.label("", 14, UiKit.MUTED)
	r["fat_note"].clip_text = true
	r["fat_note"].visible = false  # repeated the status already shown in the fatigue line
	fcol.add_child(r["fat_note"])
	h.add_child(fcol)

	# Injury risk and the rest flag.
	var rcol := pages._vbox(0)
	rcol.custom_minimum_size.x = 96
	rcol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rcol.tooltip_text = "Injury risk this week"
	rcol.mouse_filter = Control.MOUSE_FILTER_PASS
	r["risk"] = UiKit.label("", 20, UiKit.GOOD)
	rcol.add_child(r["risk"])
	r["flag"] = UiKit.label("", 13, UiKit.GOLD)
	rcol.add_child(r["flag"])
	h.add_child(rcol)

	# The intensity strip, or the injury notice.
	if s.is_injured():
		var inj := UiKit.label("INJURED  ·  %s  ·  %d wk\nRehab only: film study XP" % [s.injury_name, s.injury_weeks], 15, UiKit.BAD)
		inj.custom_minimum_size.x = 354
		inj.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(inj)
	else:
		var seg := pages._row(6)
		seg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r["btns"] = {}
		r["btn_lbls"] = {}
		for it in Training.INTENSITIES:
			var b := Button.new()
			b.custom_minimum_size = Vector2(122, 44)
			b.focus_mode = Control.FOCUS_ALL
			var box := pages._vbox(0)
			box.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.set_anchors_preset(Control.PRESET_FULL_RECT)
			box.alignment = BoxContainer.ALIGNMENT_CENTER
			b.add_child(box)
			var tl := UiKit.label(Training.label(it), 16, Color.WHITE)
			tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(tl)
			var sub := pages._row(6)
			sub.alignment = BoxContainer.ALIGNMENT_CENTER
			sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var xl := UiKit.label("", 14, UiKit.INFO)
			sub.add_child(xl)
			var fl := UiKit.label("", 14, UiKit.TEXT)
			sub.add_child(fl)
			box.add_child(sub)
			r["btns"][it] = b
			r["btn_lbls"][it] = [xl, fl]
			var pick: StringName = it
			b.pressed.connect(func():
				if s.intensity == pick:
					return
				s.intensity = pick
				_training_refresh_row(r, true)
				_training_refresh_summary(ctx))
			seg.add_child(b)
		h.add_child(seg)

	ctx["rows"].append(r)
	UiKit.fade_in(panel, delay)
	return panel


func _training_refresh_all(ctx: Dictionary, initial := false) -> void:
	for r in ctx["rows"]:
		_training_refresh_row(r, not initial)
	_training_refresh_summary(ctx)


func _training_refresh_row(r: Dictionary, animate: bool) -> void:
	var s: Soldier = r["s"]
	var ctx: Dictionary = r["ctx"]
	var it: StringName = s.intensity
	var changed: bool = r["last"] != &"" and r["last"] != it
	r["last"] = it
	var c := _train_calc(ctx, s, it)
	r["calc"] = c
	var advised := _train_rest_advised(ctx, s)
	r["advised"] = advised

	# XP: now, this week's gain, and where that leaves him.
	var xmax := float(Progression.xp_to_next(s))
	r["xp_now"].text = "XP  %d / %d" % [s.xp, int(xmax)]
	var levels := int(c["levels"])
	r["xp_gain"].text = ("+%d  LEVEL UP" % c["xp"]) if levels > 0 else "+%d" % c["xp"]
	r["xp_gain"].add_theme_color_override("font_color", UiKit.GOOD if levels > 0 else UiKit.INFO)
	var proj_in_level := xmax if levels > 0 else float(s.xp + int(c["xp"]))
	_train_set_dual(r["xp_bar"], xmax, float(s.xp), proj_in_level, func(_v): return UiKit.GOOD if levels > 0 else UiKit.INFO, animate)

	# Fatigue: now -> after, bar zones, and what that costs in matches.
	var fat := float(c["fat"])
	r["fat_now"].text = "FATIGUE  %d  %s" % [roundi(s.fatigue), Conditioning.status(s.fatigue)]
	r["fat_now"].add_theme_color_override("font_color", pages.fatigue_color(s.fatigue))
	r["fat_after"].text = "→ %d" % roundi(fat)
	r["fat_after"].add_theme_color_override("font_color", pages.fatigue_color(fat))
	_train_set_dual(r["fat_bar"], 100.0, s.fatigue, fat, func(v): return pages.fatigue_color(v), animate)
	var pen := Conditioning.penalty(fat) * 100.0
	r["fat_note"].text = "%s  ·  -%.1f%% match stats" % [Conditioning.status(fat), pen]
	r["fat_note"].add_theme_color_override("font_color", pages.fatigue_color(fat))

	# Injury risk and the flag.
	var risk := float(c["risk"])
	var risk_l: Label = r["risk"]
	if s.is_injured() or ctx["team"].green_team.has(s):
		risk_l.text = "—"
		risk_l.add_theme_color_override("font_color", UiKit.MUTED)
	else:
		risk_l.text = "%.1f%%" % (risk * 100.0)
		risk_l.add_theme_color_override("font_color", pages._risk_color(risk))
	var flag: Label = r["flag"]
	if advised:
		flag.text = "RESTING" if it == Soldier.INTENSITY_REST else "REST ADVISED"
		flag.add_theme_color_override("font_color", UiKit.GOOD if it == Soldier.INTENSITY_REST else UiKit.GOLD)
	else:
		flag.text = ""

	# Row outline: gold while he is advised to rest but is not resting.
	var hot := advised and it != Soldier.INTENSITY_REST
	var psb := UiKit.flat(UiKit.PANEL, 8, 2 if (hot or advised) else 1,
		UiKit.GOLD if hot else (Color(UiKit.GOOD, 0.5) if advised else UiKit.LINE))
	psb.set_content_margin_all(5)
	psb.content_margin_left = 10
	psb.content_margin_right = 10
	(r["panel"] as PanelContainer).add_theme_stylebox_override("panel", psb)

	# The strip: what each choice would do for him, the chosen one lit.
	if r.has("btns"):
		for opt in Training.INTENSITIES:
			var o: Dictionary = _train_calc(ctx, s, opt)
			var delta := roundi(float(o["fat"]) - s.fatigue)
			var lbls: Array = r["btn_lbls"][opt]
			lbls[0].text = "%d XP" % o["xp"]
			lbls[1].text = "%s%d FAT" % ["+" if delta > 0 else ("−" if delta < 0 else "±"), absi(delta)]
			lbls[1].add_theme_color_override("font_color", pages.fatigue_color(float(o["fat"])))
			var b: Button = r["btns"][opt]
			b.tooltip_text = "%s: +%d XP%s\nFatigue %d → %d (%s)\nInjury risk %.1f%%" % [Training.label(opt), o["xp"],
				"  (level up)" if int(o["levels"]) > 0 else "", roundi(s.fatigue), roundi(float(o["fat"])),
				Conditioning.status(float(o["fat"])), float(o["risk"]) * 100.0]
			if opt == it:
				UiKit.style_button(b, UiKit.ACCENT.darkened(0.5), UiKit.ACCENT, 6, false)
				b.add_theme_stylebox_override("normal", UiKit.flat(UiKit.ACCENT.darkened(0.5), 6, 2, UiKit.ACCENT))
			else:
				UiKit.style_button(b, UiKit.PANEL_HI, UiKit.ACCENT, 6, false)
				if advised and opt == Soldier.INTENSITY_REST:
					b.add_theme_stylebox_override("normal", UiKit.flat(UiKit.PANEL_HI, 6, 2, UiKit.GOLD))
		if changed and animate:
			Fx.pop(r["btns"][it], 1.08, 0.25)
			Fx.flash(r["xp_gain"], 0.6, 0.5)
			Fx.flash(r["fat_after"], 0.6, 0.5)
			Fx.flash(risk_l, 0.6, 0.5)


## The team-wide summary tiles above the list.
func _training_summary(ctx: Dictionary) -> Control:
	var row := pages._row(12)
	for t in [["xp", "TEAM XP THIS WEEK"], ["levels", "LEVEL-UPS"], ["fat", "AVG FATIGUE AFTER"], ["inj", "EXPECTED INJURIES"], ["rest", "REST ADVISED"], ["mix", "INTENSITY MIX"]]:
		var p := UiKit.panel(UiKit.PANEL, 10)
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := pages._vbox(2)
		p.add_child(v)
		v.add_child(UiKit.label(t[1], 13, UiKit.MUTED))
		var val := UiKit.label("", 22, UiKit.TEXT)
		v.add_child(val)
		var sub := UiKit.label("", 14, UiKit.MUTED)
		sub.clip_text = true
		sub.visible = false  # the captions under each number only restated the title
		v.add_child(sub)
		ctx["tiles"][t[0]] = {"v": val, "s": sub}
		row.add_child(p)
	return row


func _training_refresh_summary(ctx: Dictionary) -> void:
	var tiles: Dictionary = ctx["tiles"]
	var xp := 0
	var levels := 0
	var fat_now := 0.0
	var fat_after := 0.0
	var inj := 0.0
	var advised := 0
	var resting_advised := 0
	var mix := {}
	for r in ctx["rows"]:
		var s: Soldier = r["s"]
		var c: Dictionary = r["calc"]
		xp += int(c["xp"])
		if int(c["levels"]) > 0:
			levels += 1
		fat_now += s.fatigue
		fat_after += float(c["fat"])
		inj += float(c["risk"])
		if r["advised"]:
			advised += 1
			if s.intensity == Soldier.INTENSITY_REST:
				resting_advised += 1
		if not s.is_injured():
			mix[s.intensity] = int(mix.get(s.intensity, 0)) + 1
	var n := maxi(1, ctx["rows"].size())
	Fx.count_memo(tiles["xp"]["v"], "train_xp", xp, "+%d", true, 1)
	tiles["xp"]["s"].text = "across %d soldiers" % ctx["rows"].size()
	Fx.count_memo(tiles["levels"]["v"], "train_levels", levels, "%d", true, 1)
	tiles["levels"]["s"].text = "soldiers who level up"
	var avg_after := roundi(fat_after / n)
	Fx.count_memo(tiles["fat"]["v"], "train_fat", avg_after, "%d", true, -1)
	tiles["fat"]["v"].add_theme_color_override("font_color", pages.fatigue_color(fat_after / n))
	tiles["fat"]["s"].text = "now %d" % roundi(fat_now / n)
	var inj_l: Label = tiles["inj"]["v"]
	var inj_text := "%.1f" % inj
	if inj_l.text != inj_text:
		inj_l.text = inj_text
		Fx.flash(inj_l, 0.6, 0.5)
	inj_l.add_theme_color_override("font_color", pages._risk_color(inj / n))
	tiles["inj"]["s"].text = "chance-weighted, this week"
	Fx.count_memo(tiles["rest"]["v"], "train_rest", advised - resting_advised, "%d", true, -1)
	tiles["rest"]["v"].add_theme_color_override("font_color", UiKit.GOLD if advised > resting_advised else UiKit.GOOD)
	tiles["rest"]["s"].text = "%d advised, %d resting" % [advised, resting_advised]
	var parts: PackedStringArray = []
	for it in Training.INTENSITIES:
		parts.append("%s %d" % [Training.label(it)[0], int(mix.get(it, 0))])
	tiles["mix"]["v"].text = "  ".join(parts)
	tiles["mix"]["v"].add_theme_font_size_override("font_size", UiKit.fs(18))
	tiles["mix"]["s"].text = "Rest · Light · Normal · Heavy"
	if ctx.has("rest_btn"):
		var rb: Button = ctx["rest_btn"]
		rb.text = "Rest advised (%d)" % (advised - resting_advised)
		rb.disabled = advised == resting_advised


## The user's weekly training results: XP gained, the new XP bar and any skill points earned.
func training_results() -> Control:
	var season := pages._season()
	var team := season.user_team()
	var report: Dictionary = season.user_training_report
	var v := pages._vbox(3)
	var total_xp := 0
	var total_sp := 0
	for r in report.values():
		total_xp += int(r["xp"])
		total_sp += int(r["points"])
	var top := pages._row(16)
	var summary := UiKit.label("%s training complete  -  +%d XP across the roster%s" % [season.week_label(season.week), total_xp,
		("  -  %d skill points earned" % total_sp) if total_sp > 0 else ""], 20, Color.WHITE)
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(summary)
	v.add_child(top)
	UiKit.dock_footer(v, UiKit.nav_footer(UiKit.action_button("Continue", func(): pages.hub.go_home(), 20)))
	var list: Array = team.org().filter(func(x: Soldier): return report.has(x.id))
	list.sort_custom(func(a: Soldier, b: Soldier): return pages._slot_order(team, a) < pages._slot_order(team, b))
	# The bars replay once per week's results, not every time the page is reopened.
	var fx_key := "%d-%d" % [season.year, season.week]
	var animate := pages._training_fx_key != fx_key and not Fx.is_reduced()
	pages._training_fx_key = fx_key
	var n := 0
	for so: Soldier in list:
		var r: Dictionary = report[so.id]
		var row := pages._row(14)
		var name_l := UiKit.label("%s  %s" % [pages._slot_tag(team, so), so.display_name()], 16, Color.WHITE)
		name_l.custom_minimum_size.x = 300
		name_l.clip_text = true
		row.add_child(name_l)
		var it_l := UiKit.label(Training.label(r["intensity"]), 15, UiKit.MUTED)
		it_l.custom_minimum_size.x = 100
		row.add_child(it_l)
		var xp_l := UiKit.label("+%d XP" % int(r["xp"]), 16, UiKit.INFO)
		xp_l.custom_minimum_size.x = 100
		row.add_child(xp_l)
		var prog: Array = Progression.xp_progress(so)
		var meter := pages._meter("XP", prog[0], prog[1], UiKit.INFO, "%d / %d" % [prog[0], prog[1]])
		row.add_child(meter)
		var badge: Label = null
		if int(r["points"]) > 0:
			badge = UiKit.label("  LEVEL UP  +%d SP" % int(r["points"]), 17, UiKit.GOOD)
			row.add_child(badge)
		if Progression.can_level_up(so):
			row.add_child(UiKit.label("  can level up", 15, UiKit.GOOD))
		v.add_child(pages._click_wrap(row, func(): pages.open_player(so), 32))
		if animate:
			_animate_xp_row(row, meter, xp_l, badge, so, r, minf(0.8, 0.05 * n) / XP_ANIM_SPEED)
		n += 1
	return v


## Replays one training-results row: the "+N XP" counts up, a "+N" floats off the bar and the bar fills
## from where it was. Each level crossed fills it to the end, flashes it, stamps the LEVEL UP badge
## and washes the row green, then restarts the bar from 0 for the next level. The end state is
## always the real progress, so skipping (a click) just lands there.
func _animate_xp_row(row: Control, meter: Control, xp_l: Label, badge: Label, so: Soldier, r: Dictionary, delay: float) -> void:
	if not r.has("xp_before"):
		return
	var bar: ProgressBar = meter.get_meta(&"bar")
	var detail: Label = meter.get_meta(&"detail")
	var gained := int(r["xp"])
	var levels := int(r["levels"])
	var cur_max := Progression.xp_to_next(so)
	var final_prog: Array = Progression.xp_progress(so)
	bar.max_value = cur_max
	bar.value = int(r["xp_before"])
	detail.text = "%d / %d" % [int(r["xp_before"]), cur_max]
	if badge != null:
		badge.modulate.a = 0.0
	Fx.count_between(xp_l, 0, gained, "+%d XP", 0.6 / XP_ANIM_SPEED, delay)
	var tw := Fx.tween(row, true)
	tw.tween_interval(delay)
	tw.tween_callback(func():
		var frac := float(bar.value) / maxf(1.0, float(bar.max_value))
		Fx.rise_text(bar, "+%d" % gained, UiKit.INFO, 18, Vector2(bar.size.x * frac, 2)))
	var from_xp := int(r["xp_before"])
	for i in levels + 1:
		var last := i == levels
		var seg_max := cur_max
		var to_xp: int = int(final_prog[0]) if last else seg_max
		var seg_t := (0.15 + 0.6 * float(to_xp - from_xp) / maxf(1.0, float(seg_max))) / XP_ANIM_SPEED
		tw.tween_method(func(x: float):
			bar.value = x
			detail.text = "%d / %d" % [roundi(x), seg_max], float(from_xp), float(to_xp), seg_t).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		if last:
			break
		var first := i == 0
		var next_max := cur_max
		tw.tween_callback(func():
			Fx.cue(&"level_up")
			Fx.flash(bar, 1.2, 0.5)
			Fx.wash(row, Color(UiKit.GOOD, 0.28), 0.9)
			if first and badge != null:
				Fx.stamp(badge)
			bar.max_value = next_max
			bar.value = 0
			detail.text = "0 / %d" % next_max)
		tw.tween_interval(0.3 / XP_ANIM_SPEED)
		cur_max = next_max
		from_xp = 0
	tw.tween_callback(func():
		bar.max_value = final_prog[1]
		bar.value = final_prog[0]
		detail.text = "%d / %d" % [final_prog[0], final_prog[1]]
		if badge != null:
			badge.modulate.a = 1.0)


func injuries() -> Control:
	var s := pages._season()
	var v := pages._vbox()
	v.add_child(pages._section("INJURY REPORT"))
	var rows: Array = []
	var colors := {}
	var hl := {}
	var hurt: Array = []
	for t in s.league.teams:
		for so in t.injured():
			hurt.append(so)
			if t.user_controlled:
				hl[rows.size()] = UiKit.MINE
			colors[rows.size()] = {4: UiKit.BAD}
			rows.append([t.abbrev, so.full_name(), so.age, so.injury_name, "%d wk" % so.injury_weeks, so.stats[Stats.INJURY], so.stats[Stats.TOUGHNESS]])
	if rows.is_empty():
		v.add_child(FrontEnd.empty_note("No current injuries."))
	else:
		v.add_child(UiKit.table(["TEAM", "NAME", "AGE", "INJURY", "OUT", "INJ", "TGH"], rows, [60, 220, 50, 220, 70, 50, 50], hl, colors, func(i: int): pages.open_player(hurt[i])))
	v.add_child(pages._section("THIS SEASON"))
	var log_rows: Array = []
	var logged: Array = []
	for i in range(s.injury_log.size() - 1, -1, -1):
		var e: Dictionary = s.injury_log[i]
		var so: Soldier = e["soldier"]
		logged.append(so)
		var t: Team = e["team"]
		log_rows.append([s.week_label(e["week"]), t.abbrev, so.full_name(), e["name"], "%d wk" % e["weeks"]])
	if log_rows.is_empty():
		v.add_child(FrontEnd.empty_note("No injuries yet this season."))
	else:
		v.add_child(UiKit.table(["WHEN", "TEAM", "NAME", "INJURY", "OUT"], log_rows, [110, 60, 220, 220, 70], {}, {}, func(i: int): pages.open_player(logged[i])))
	return v


func _status_text(s: Soldier) -> String:
	if s.is_injured():
		return "INJ %dw" % s.injury_weeks
	return Conditioning.status(s.fatigue)


func team_stats() -> Control:
	var team := pages._season().user_team()
	var v := pages._vbox()
	var lines := pages.season_totals().filter(func(t): return t["team"] == team)
	if lines.is_empty():
		v.add_child(FrontEnd.empty_note("No matches played yet this season."))
		return v
	v.add_child(_stats_table(lines, false, &"team_stats", func(): pages.hub.page_refresh("Team Stats", team_stats)))
	return v


## Every soldier who has played this season, any team.
func league_stats() -> Control:
	var v := pages._vbox()
	var lines := pages.season_totals()
	if lines.is_empty():
		v.add_child(FrontEnd.empty_note("No matches played yet this season."))
		return v
	v.add_child(_stats_table(lines, true, &"league_stats", func(): pages.hub.refresh_current()))
	return v


## Sortable season stat table (one row per soldier); rows open the player card.
func _stats_table(lines: Array, show_team: bool, mode: StringName, rebuild: Callable) -> Control:
	var cols: Array = [["PLAYER", 280, &"name"]]
	if show_team:
		cols.append(["TEAM", 56, &"team"])
	cols.append_array([["POS", 90, &"role"], ["GP", 40, &"matches"], ["K", 48, &"kills"], ["D", 48, &"deaths"], ["A", 48, &"assists"],
		["K/D", 54, &"kd"], ["SAVES", 58, &"saves"], ["DMG", 66, &"damage"], ["HS", 48, &"headshots"], ["HS%", 54, &"hs"],
		["HIT%", 56, &"hit"], ["WIPES", 58, &"wipes"], ["HILL", 64, &"hill_s"], ["CAPS", 50, &"caps"], ["MVP", 48, &"mvps"]])
	var st := pages._sort_state(mode)
	var key: StringName = st[0]
	var desc: bool = st[1]
	var list := lines.duplicate()
	list.sort_custom(func(a: Dictionary, b: Dictionary):
		var va: Variant = pages._stat_value(a, key)
		var vb: Variant = pages._stat_value(b, key)
		if va == vb:
			return (a["soldier"] as Soldier).id < (b["soldier"] as Soldier).id
		return va > vb if desc else va < vb)
	var rows: Array = []
	var colors := {}
	var user := pages._season().user_team()
	var hl := {}
	for i in list.size():
		var t: Dictionary = list[i]
		var so: Soldier = t["soldier"]
		var row: Array = [so.display_name()]
		if show_team:
			row.append(pages._stat_value(t, &"team"))
			if t["team"] == user:
				hl[i] = UiKit.MINE
		row.append_array([pages._stat_value(t, &"role"), t["matches"], t["kills"], t["deaths"], t["assists"], "%.2f" % pages._stat_value(t, &"kd"),
			t["saves"], int(t["damage"]), t["headshots"], "%d%%" % roundi(100.0 * pages._stat_value(t, &"hs")),
			"%d%%" % roundi(100.0 * pages._stat_value(t, &"hit")), t["wipes"], MatchEngine._fmt_secs(t["hill_s"]), t["caps"], t["mvps"]])
		rows.append(row)
		colors[i] = {0: Color.WHITE}
	var headers: Array = []
	var widths: Array = []
	for c in cols:
		headers.append(c[0])
		widths.append(c[1])
	var table := UiKit.table(headers, rows, widths, hl, colors, func(i: int): pages.open_player(list[i]["soldier"]))
	var old_header := table.get_child(0)
	table.remove_child(old_header)
	old_header.queue_free()
	var sort_header := pages._sort_header(mode, cols, rebuild)
	table.add_child(sort_header)
	table.move_child(sort_header, 0)
	return table
