class_name ScoutDraftPages
extends RefCounted
## ScoutDraftPages: functions split out of franchise_pages.gd unchanged (see that file). `pages` is the original object.

var pages: FranchisePages

func _filter_row(title: String, rebuild: Callable) -> HBoxContainer:
	var row := pages._row(8)
	var options := [[-1, "All"], [Scheme.Role.FRONTMAN, "Frontman"], [Scheme.Role.CENTER, "Center"], [Scheme.Role.FLEX, "Flex"]]
	for o in options:
		var val: int = o[0]
		var b := pages._seg(o[1], pages.role_filter == val, func():
			pages.role_filter = val
			pages.hub.replace(title, rebuild), 15)
		b.custom_minimum_size.x = 110
		row.add_child(b)
	row.add_child(_fav_toggle(title, rebuild))
	return row


## Shared "★ Favorites" filter toggle (Scouting, Draft Room, Mock Draft).
func _fav_toggle(title: String, rebuild: Callable) -> Button:
	var b := UiKit.button("[ ★ Favorites ]" if pages.favorites_only else "★ Favorites", func():
		pages.favorites_only = not pages.favorites_only
		pages.hub.replace(title, rebuild), 15)
	b.tooltip_text = "Show only prospects you've starred."
	return b


func _filtered(list: Array[Prospect]) -> Array[Prospect]:
	var out: Array[Prospect] = []
	for p in list:
		if pages.role_filter != -1 and int(p.listed_role) != pages.role_filter:
			continue
		if pages.region_filter != "" and LeagueData.region_of(p.soldier.home_state) != pages.region_filter:
			continue
		if pages.favorites_only and not p.favorite:
			continue
		out.append(p)
	return out


## Scouting toolbar: the once-a-season region scout, auto-scout and the draft shortcuts in one panel.
func _scout_toolbar(d: Draft) -> Control:
	var pn := UiKit.panel(UiKit.PANEL, 4)
	var h := pages._row(28)
	var reg := pages._vbox(4)
	var rr := pages._row(6)
	for region in LeagueData.DIVISIONS:
		var rname: String = region
		var b := UiKit.button("%s (%d)" % [rname, d.in_region(rname).size()], func():
			var n := d.scout_region(rname)
			pages.hub.app.toast("Scouted %d prospects from the %s region." % [n, rname] if n >= 0 else "Region scout already used this season.")
			pages.hub.replace("Scouting", scouting), 15)
		b.disabled = d.region_scouted != "" or pages._season().preseason_camp
		rr.add_child(b)
	reg.add_child(rr)
	# The free once-a-season region scout goes away once it has been used.
	if d.region_scouted == "":
		h.add_child(reg)
	var auto := pages._vbox(4)
	var ar := pages._row(6)
	for lvl in Draft.AUTO_SCOUT_LEVELS:
		var level: int = lvl
		var b := UiKit.button("Up to %d points" % level, func():
			var n := d.auto_scout(level)
			pages.hub.app.toast("Auto-scouted %d prospects. %d points left." % [n, d.scout_points])
			pages.hub.replace("Scouting", scouting), 15)
		b.disabled = d.scout_points <= 0
		ar.add_child(b)
	auto.add_child(ar)
	h.add_child(auto)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(spacer)
	# The Mock Draft / Draft Room buttons are tabs of the Draft view now.
	pn.add_child(h)
	return pn


## Position and region filters plus the favorites toggle on one line, the grade legend on the right.
func _scout_filters() -> Control:
	var h := pages._row(10)
	h.add_child(UiKit.label("POSITION", 12, UiKit.MUTED))
	for o in [[-1, "All"], [Scheme.Role.FRONTMAN, "Frontman"], [Scheme.Role.CENTER, "Center"], [Scheme.Role.FLEX, "Flex"]]:
		var val: int = o[0]
		h.add_child(pages._seg(o[1], pages.role_filter == val, func():
			pages.role_filter = val
			pages.hub.replace("Scouting", scouting), 15))
	var gap := Control.new()
	gap.custom_minimum_size.x = 18
	h.add_child(gap)
	h.add_child(UiKit.label("REGION", 12, UiKit.MUTED))
	for region in [""] + LeagueData.DIVISIONS:
		var reg: String = region
		h.add_child(pages._seg("All" if reg == "" else reg, pages.region_filter == reg, func():
			pages.region_filter = reg
			pages.hub.replace("Scouting", scouting), 15))
	h.add_child(_fav_toggle("Scouting", scouting))
	# The grade legend ("Grades: Poor ... Elite") was removed.
	return h


## Sortable prospect header (shared by Scouting and the Draft Room).
func _prospect_header(rebuild: Callable) -> Control:
	var cols := [["", FranchisePages.PCOL_PORTRAIT], ["PROSPECT", FranchisePages.PCOL_NAME, &"name", FranchisePages.PCOL_NAME_STRETCH], ["SCOUT", FranchisePages.PCOL_AREA, &"area"], ["PROJECTED", FranchisePages.PCOL_PROJ, &"proj"]]
	for g in Stats.GROUP_ORDER:
		cols.append([Stats.GROUP_LABELS[g].to_upper(), FranchisePages.PCOL_GROUP, g, FranchisePages.PCOL_GROUP_STRETCH])
	return pages._sort_header(&"prospects", cols, rebuild, FranchisePages.PCOL_TRAIL)


## Sort value for a prospect column: a group sorts by its displayed window (middle, then floor), with the hidden scout
## grade as the last tiebreak (unscouted groups sink to the bottom).
func _prospect_value(p: Prospect, key: StringName) -> Variant:
	match key:
		&"name": return p.soldier.last_name + " " + p.soldier.first_name
		&"proj": return p.projected_rank
		&"area": return -_area_rank(p.scout_grade().trim_suffix("?"))
	return Draft.group_sort_key(p, key)


func _area_rank(g: String) -> int:
	for i in Draft.AREA_GRADES.size():
		if Draft.AREA_GRADES[i][0] == g:
			return i
	return Draft.AREA_GRADES.size()


## Prospects in the current prospect sort (default: the consensus big board).
func _sorted_prospects(list: Array[Prospect]) -> Array[Prospect]:
	var st := pages._sort_state(&"prospects")
	var key: StringName = st[0]
	var desc: bool = st[1]
	if key == &"proj":
		desc = not desc  # rank 1 is the best, so "best first" means ascending
	var out: Array[Prospect] = list.duplicate()
	out.sort_custom(func(a: Prospect, b: Prospect):
		var va: Variant = _prospect_value(a, key)
		var vb: Variant = _prospect_value(b, key)
		if va == vb:
			return a.projected_rank < b.projected_rank
		return va > vb if desc else va < vb)
	return out


## One grade column in the table: the tier bar, then the revealed grade in its color (a range shows
## its two ends as generic words; a pinned group shows the group's own tier name).
func _grade_cell(g: StringName, w: Variant) -> Control:
	var v := pages._vbox(4)
	v.custom_minimum_size.x = FranchisePages.PCOL_GROUP
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_stretch_ratio = FranchisePages.PCOL_GROUP_STRETCH
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(TierBar.new(w, 10.0))
	var txt := "[color=#8b97ab]not scouted[/color]"
	if w != null:
		var wv: Vector2i = w
		if wv.x == wv.y:
			txt = "[color=%s]%s[/color]" % [UiKit.hex(FranchisePages.TIER_COLORS[wv.y]), Draft.tier_name(g, wv.y)]
		else:
			txt = "[color=%s]%s[/color] [color=#8b97ab]to[/color] [color=%s]%s[/color]" % [UiKit.hex(FranchisePages.TIER_COLORS[wv.x]), FranchisePages.TIER_WORDS[wv.x],
				UiKit.hex(FranchisePages.TIER_COLORS[wv.y]), FranchisePages.TIER_WORDS[wv.y]]
	var l := UiKit.rich(txt, 14)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.clip_contents = true
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(l)
	return v


func _two_lines(top: String, top_color: Color, bottom: String, width: int, top_size := 16, bottom_color := UiKit.MUTED, stretch := 0.0) -> Control:
	var v := pages._vbox(2)
	v.custom_minimum_size.x = width
	if stretch > 0.0:
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.size_flags_stretch_ratio = stretch
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var a := UiKit.label(top, top_size, top_color)
	a.clip_text = true
	v.add_child(a)
	if bottom != "":
		var b := UiKit.label(bottom, 13, bottom_color)
		b.clip_text = true
		v.add_child(b)
	return v


## One prospect row: the row itself opens the scouting report; the action button sits at the end.
func _prospect_row(p: Prospect, action_text: String, action_enabled: bool, action: Callable) -> Control:
	var row := pages._row(FranchisePages.PCOL_SEP)
	var info := Button.new()
	UiKit.style_button(info, UiKit.PANEL, UiKit.ACCENT, 6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.custom_minimum_size = Vector2(FranchisePages.PCOL_PORTRAIT + FranchisePages.PCOL_NAME + FranchisePages.PCOL_AREA + FranchisePages.PCOL_PROJ + FranchisePages.PCOL_GROUP * Stats.GROUP_ORDER.size()
		+ FranchisePages.PCOL_SEP * (3 + Stats.GROUP_ORDER.size()) + 28, 50)
	info.pressed.connect(func(): pages.hub.open(p.soldier.full_name(), func(): return prospect(p)))
	var hb := pages._row(FranchisePages.PCOL_SEP)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 14
	hb.offset_right = -14
	hb.offset_top = 3
	hb.offset_bottom = -3
	info.add_child(hb)
	var face := Portrait.new(p.soldier, FranchisePages.PCOL_PORTRAIT)
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(face)
	hb.add_child(_two_lines(("★ " if p.favorite else "") + p.soldier.full_name(), Color.WHITE,
		"age %d  -  %s  -  %s" % [p.soldier.age, Scheme.ROLE_NAMES[p.listed_role], p.soldier.home_state], FranchisePages.PCOL_NAME, 17, UiKit.MUTED, FranchisePages.PCOL_NAME_STRETCH))
	var gr := p.scout_grade().trim_suffix("?")
	var area := UiKit.label(p.scout_grade(), 20, FranchisePages.AREA_COLORS.get(gr, UiKit.TEXT))
	area.custom_minimum_size.x = FranchisePages.PCOL_AREA
	area.tooltip_text = ("Confirmed grade: fully scouted, this is where he really ranks in the class\n(A = top 5%%, F = bottom)." if p.grade_confirmed() else
		"Scout grade: your area scouts' quick read on where he ranks in this class\n(A = top 5%%, F = bottom). A noisy hint - scout him to %d points to confirm his true grade.") % ([] if p.grade_confirmed() else [Draft.MAX_POINTS_PER_PROSPECT])
	area.mouse_filter = Control.MOUSE_FILTER_PASS
	area.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	area.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(area)
	var status := "scouted %d/%d" % [p.points, Draft.MAX_POINTS_PER_PROSPECT]
	if not p.is_available():
		status = "pick %d - %s" % [p.pick_number, p.drafted_by.abbrev]
	hb.add_child(_two_lines(Draft.projection_text(p.projected_rank), UiKit.ACCENT, status, FranchisePages.PCOL_PROJ, 15))
	for g in Stats.GROUP_ORDER:
		var cell := _grade_cell(g, p.reveals.get(g))
		cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(cell)
	row.add_child(info)
	var act := UiKit.action_button(action_text, action, 15) if action_enabled and action_text.begins_with("Draft") else UiKit.button(action_text, action, 15)
	act.custom_minimum_size = Vector2(FranchisePages.PCOL_ACTION, 50)
	act.disabled = not action_enabled
	row.add_child(act)
	if p.is_available():
		var star := UiKit.button("★" if p.favorite else "☆", func():
			p.favorite = not p.favorite
			pages.hub.refresh_current(), 18)
		star.custom_minimum_size = Vector2(FranchisePages.PCOL_STAR, 50)
		star.tooltip_text = "Favorite: auto-scout covers favorites first"
		row.add_child(star)
	else:
		var pad := Control.new()
		pad.custom_minimum_size = Vector2(FranchisePages.PCOL_STAR, 50)
		row.add_child(pad)
	return row


func _scout_and_toast(p: Prospect) -> void:
	var gs := pages._season().draft.scout(p)
	if gs.is_empty():
		pages.hub.app.toast("Can't scout %s." % p.soldier.short_name())
		return
	var parts: PackedStringArray = []
	for g in gs:
		parts.append("%s: %s" % [Stats.GROUP_LABELS[g], Draft.window_text(g, p.reveals[g])])
	var note := ""
	if not p.notes.is_empty():
		note = "\nNew note: " + String(p.notes[-1]["text"])
	pages.hub.app.toast("%s  %s%s" % [p.soldier.short_name(), "   ".join(parts), note])


func _grade_legend() -> Control:
	var names := ["Poor", "Below average", "Average", "Good", "Elite"]
	var parts: PackedStringArray = []
	for i in names.size():
		parts.append("[color=%s]%s[/color]" % [UiKit.hex(FranchisePages.TIER_COLORS[i]), names[i]])
	var legend := UiKit.rich("[color=#8b97ab]Grades:[/color]  " + "   ".join(parts), 14)
	legend.autowrap_mode = TextServer.AUTOWRAP_OFF
	legend.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return legend


## Title, the scout points on hand and the how-it-works toggle.
func _scout_banner(d: Draft) -> Control:
	var h := pages._row(20)
	var left := pages._vbox(2)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(UiKit.display("%d DRAFT CLASS" % d.year, 22, UiKit.TEXT))
	# The "scout a prospect to sharpen his grades..." subtitle and the "How scouting works" toggle were removed (HelpText).
	h.add_child(left)
	var pts := UiKit.panel(UiKit.PANEL_HI, 6)
	var pv := pages._row(10)
	var big := UiKit.label(str(d.scout_points), 22, UiKit.INFO)
	big.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pv.add_child(big)
	var sub := UiKit.label("SCOUT POINTS  (+%d / week)" % pages._season().scout_points_per_week(), 13, UiKit.MUTED)
	sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pv.add_child(sub)
	pts.add_child(pv)
	pts.tooltip_text = "Unspent points carry over."
	h.add_child(pts)
	return h


func _scout_help() -> Control:
	var pn := UiKit.panel(UiKit.PANEL, 10)
	var l := UiKit.label("SCOUT is the grade from your area scouts: a quick read on where he ranks in the whole class (A = top 5%%, F = bottom) - a noisy hint, marked with a '?'. Scout him to %d points and the '?' drops: that's his true grade.\nEach point scouts 2 random stat groups: the first look shows a 3-grade range, a second narrows it to 2; once every group is down to 2 grades, each point pins 1 group to its exact grade. Every point also adds a NOTE about one rating in those groups - where it ranks in the class.\nProjected rounds are the league consensus. His potential stays hidden until draft day." % Draft.MAX_POINTS_PER_PROSPECT, 14, UiKit.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pn.add_child(l)
	return pn


## The latest prospect stories, two across.
func _scout_news(d: Draft) -> Control:
	var v := pages._vbox(6)
	var h := pages._row(10)
	var recent: Array = d.news.slice(maxi(0, d.news.size() - 2))
	recent.reverse()
	for n in recent:
		var card := _story_panel(n, true, true)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(card)
	v.add_child(h)
	return v


func scouting() -> Control:
	var d := pages._season().draft
	var v := pages._vbox(8)
	v.add_child(_scout_banner(d))
	if pages._scout_help_open:
		v.add_child(_scout_help())
	if pages._season().preseason_camp:
		v.add_child(UiKit.label("Scouting opens in Week 1. Your first %d points arrive when training camp ends." % pages._season().scout_points_per_week(), 18, UiKit.ACCENT))
	v.add_child(_scout_toolbar(d))
	if not d.news.is_empty():
		v.add_child(_scout_news(d))
	v.add_child(_scout_filters())
	var list := _sorted_prospects(_filtered(d.prospects))
	var rows := pages._vbox(3)
	rows.add_child(_prospect_header(func(): pages.hub.replace("Scouting", scouting)))
	for p in list:
		var prospect_ref := p
		rows.add_child(_prospect_row(p, "Scout", d.can_scout(p), func():
			_scout_and_toast(prospect_ref)
			pages.hub.replace("Scouting", scouting)))
	v.add_child(rows)
	return v


## The scouting report on one prospect: who he is, a tier bar per stat group and the notes each scout point earned.
func prospect(p: Prospect) -> Control:
	var d := pages._season().draft
	var v := pages._vbox(14)
	v.add_child(_prospect_hero(p, d))
	var cols := pages._row(18)
	var left := pages._vbox(10)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 3.0
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for g in Stats.GROUP_ORDER:
		grid.add_child(_prospect_group_card(p, g))
	left.add_child(grid)
	cols.add_child(left)
	var right := pages._vbox(10)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 2.0
	right.add_child(_prospect_notes(p))
	var stories: Array = d.news_for(p)
	if not stories.is_empty():
		for n in stories:
			right.add_child(_story_panel(n, false))
	cols.add_child(right)
	v.add_child(cols)
	return v


## Portrait, name, origin and the headline numbers, with the scout / favorite buttons.
func _prospect_hero(p: Prospect, d: Draft) -> Control:
	var s := p.soldier
	var pn := UiKit.panel(UiKit.PANEL, 12)
	var h := pages._row(24)
	var face := Portrait.new(s, 150)
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(face)
	var mid := pages._vbox(6)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mid.add_child(UiKit.label(("%s %s" % [s.first_name, s.last_name]).to_upper(), 15, UiKit.ACCENT))
	var callsign := ("\"%s\"" % s.callsign.to_upper()) if s.callsign != "" else s.last_name.to_upper()
	mid.add_child(UiKit.label(callsign, 40, Color.WHITE))
	var origin := LeagueData.state_name(s.home_state) if s.home_state != "" else "Unknown"
	var region := LeagueData.region_of(s.home_state) if s.home_state != "" else ""
	var tail := ""
	if not p.is_available():
		tail = "   -   DRAFTED BY %s, PICK %d" % [p.drafted_by.name.to_upper(), p.pick_number]
	mid.add_child(UiKit.label("%s PROSPECT   -   AGE %d   -   %s%s%s" % [Scheme.ROLE_NAMES[p.listed_role].to_upper(), s.age, origin.to_upper(),
		(" (%s)" % region.to_upper()) if region != "" else "", tail], 15, UiKit.MUTED))
	if s.callsign == "":
		mid.add_child(UiKit.label("No callsign yet - he earns one when he is drafted.", 13, UiKit.MUTED))
	var facts := pages._row(12)
	var gr := p.scout_grade().trim_suffix("?")
	facts.add_child(pages._fact_box("SCOUT GRADE", "[color=%s]%s[/color]" % [UiKit.hex(FranchisePages.AREA_COLORS.get(gr, UiKit.TEXT)), p.scout_grade()]))
	facts.add_child(pages._fact_box("PROJECTED", "[color=#f59e0b]%s[/color]" % Draft.projection_text(p.projected_rank)))
	facts.add_child(pages._fact_box("BIG BOARD", "#%d" % p.projected_rank))
	facts.add_child(pages._fact_box("POTENTIAL", "[color=#8b97ab]Unknown[/color]"))
	facts.add_child(pages._fact_box("SCOUTED", "%d / %d" % [p.points, Draft.MAX_POINTS_PER_PROSPECT]))
	mid.add_child(facts)
	h.add_child(mid)
	var actions := pages._vbox(8)
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var pts := UiKit.rich("[color=#38bdf8][font_size=30]%d[/font_size][/color]  scout points" % d.scout_points, 16)
	pts.autowrap_mode = TextServer.AUTOWRAP_OFF
	actions.add_child(pts)
	var b := UiKit.button("Scout (1 point)", func():
		_scout_and_toast(p)
		pages.hub.replace(s.full_name(), func(): return prospect(p)), 18)
	b.custom_minimum_size = Vector2(220, 48)
	b.disabled = not d.can_scout(p)
	actions.add_child(b)
	var fav := UiKit.button("★ Favorited" if p.favorite else "☆ Favorite", func():
		p.favorite = not p.favorite
		pages.hub.replace(s.full_name(), func(): return prospect(p)), 16)
	fav.tooltip_text = "Star this prospect to filter for him in Scouting, the Draft Room and the Mock Draft."
	actions.add_child(fav)
	if not p.is_available() and d.is_complete():
		actions.add_child(UiKit.button("Full profile", func(): pages.open_player(s), 16))
	h.add_child(actions)
	pn.add_child(h)
	return pn


## One stat group: name and times scouted, the tier bar and what the window says.
func _prospect_group_card(p: Prospect, g: StringName) -> Control:
	var times: int = p.scouts.get(g, 0)
	var w: Variant = p.reveals.get(g)
	var pn := UiKit.panel(UiKit.PANEL, 10)
	pn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := pages._vbox(8)
	var head := pages._row(8)
	var title := UiKit.display(Stats.GROUP_LABELS[g].to_upper(), 20, UiKit.TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var dots := ""
	for i in Draft.WINDOW_WIDTHS.size():
		dots += "●" if i < times else "○"
	var dl := UiKit.label("%s  %s" % [dots, "not scouted" if w == null else ("scouted %d time%s" % [times, "" if times == 1 else "s"])], 13, UiKit.MUTED)
	dl.tooltip_text = "Each scout look narrows the window: 5 grades, then 3, then 2, then his exact grade."
	head.add_child(dl)
	v.add_child(head)
	v.add_child(TierBar.new(w, 26.0))
	var line := pages._row(0)
	if w == null:
		pass  # ("Spend a scout point to get a first look." is stashed in HelpText)
	else:
		var wv: Vector2i = w
		var txt: String
		if wv.x == wv.y:
			txt = "[color=%s]%s[/color]  [color=#8b97ab]exact grade[/color]" % [UiKit.hex(FranchisePages.TIER_COLORS[wv.y]), Draft.tier_name(g, wv.y)]
		else:
			txt = "[color=%s]%s[/color]  [color=#8b97ab]to[/color]  [color=%s]%s[/color]" % [UiKit.hex(FranchisePages.TIER_COLORS[wv.x]), Draft.tier_name(g, wv.x),
				UiKit.hex(FranchisePages.TIER_COLORS[wv.y]), Draft.tier_name(g, wv.y)]
		var r := UiKit.rich(txt, 17)
		r.autowrap_mode = TextServer.AUTOWRAP_OFF
		line.add_child(r)
	v.add_child(line)
	pn.add_child(v)
	return pn


## The notes box: one note per scout point, newest first, each about a single rating.
func _prospect_notes(p: Prospect) -> Control:
	var pn := UiKit.panel(UiKit.PANEL, 10)
	var v := pages._vbox(8)
	v.add_child(UiKit.display("SCOUT NOTES  (%d)" % p.notes.size(), 20, UiKit.TEXT))
	for i in range(p.notes.size() - 1, -1, -1):
		var n: Dictionary = p.notes[i]
		var mood: int = n["mood"]
		var row := UiKit.panel(UiKit.PANEL_HI, 8)
		var h := pages._row(10)
		var icon := UiKit.label(FranchisePages.NOTE_ICONS[mood], 16, FranchisePages.NOTE_COLORS[mood])
		icon.custom_minimum_size.x = 34
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(icon)
		var col := pages._vbox(0)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var t := UiKit.label(n["text"], 16, Color.WHITE)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(t)
		col.add_child(UiKit.label("Scout point %d  -  %s  -  %s" % [int(n["point"]), Stats.LABELS[n["stat"]], Stats.GROUP_LABELS[Stats.group_of(n["stat"])]], 12, UiKit.MUTED))
		h.add_child(col)
		row.add_child(h)
		v.add_child(row)
	pn.add_child(v)
	return pn


## Called after every draft-room pick. Roster cut-downs now happen when the roster review opens.
func _after_pick() -> void:
	pass


func _draft_clock(d: Draft, refresh: Callable) -> Control:
	var t := d.on_the_clock()
	if pages._clock_pick != d.next_pick:
		pages._clock_pick = d.next_pick
		pages._clock_left = FranchisePages.USER_PICK_SECONDS if t.user_controlled else FranchisePages.CPU_PICK_SECONDS
	var lbl := UiKit.label(pages.clock_text(pages._clock_left), 34, UiKit.ACCENT if t.user_controlled else UiKit.TEXT)
	lbl.custom_minimum_size.x = 110
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var timer := Timer.new()
	timer.wait_time = 0.1
	timer.autostart = true
	lbl.add_child(timer)
	timer.timeout.connect(func():
		if pages._clock_pick != d.next_pick or d.is_complete():
			timer.stop()
			return
		if pages._draft_paused:
			return
		pages._clock_left -= timer.wait_time
		lbl.text = pages.clock_text(pages._clock_left)
		if t.user_controlled and pages._clock_left <= 10.0:
			lbl.add_theme_color_override("font_color", UiKit.BAD)
		if pages._clock_left > 0.0:
			return
		timer.stop()
		var p := d.ai_pick()
		if p != null and t.user_controlled:
			pages.hub.app.toast("Time's up! Auto-picked %s (%s). He joins your Green Team." % [p.soldier.full_name(), Scheme.ROLE_NAMES[p.listed_role]])
		_after_pick()
		refresh.call_deferred())
	return lbl


func draft_room() -> Control:
	var s := pages._season()
	var d := s.draft
	var user := s.user_team()
	var v := pages._vbox(12)
	if not d.is_started():
		v.add_child(UiKit.label("The %d draft is held after the Final." % d.year, 22, Color.WHITE))
		v.add_child(UiKit.button("Go to Scouting", pages.hub.open_scouting))
		return v
	if s.offseason_stage in [Season.OFF_RESIGN, Season.OFF_FREE_AGENCY]:
		var fa_now := s.offseason_stage == Season.OFF_FREE_AGENCY
		v.add_child(UiKit.label("Free agency (day %d of %d) comes first: the draft starts after it." % [s.fa_day, Season.FA_DAYS] if fa_now
			else "Re-signing window: free agency, then the draft, follow.", 22, Color.WHITE))
		var nav := pages._row()
		nav.add_child(UiKit.button("Free Agents" if fa_now else "Re-sign Players", pages.hub.open_free_agents if fa_now else pages.hub.open_resign))
		nav.add_child(UiKit.button("Scouting", pages.hub.open_scouting))
		nav.add_child(UiKit.button("Mock Draft", pages.hub.open_mock_draft))
		v.add_child(nav)
		return v
	var refresh := func(): pages.hub.replace("Draft Room", draft_room)
	if not d.is_complete():
		var t := d.on_the_clock()
		var head := "%s[font_size=24][color=%s]%s[/color][/font_size]   Round %d  -  Pick %d of %d" % [UiKit.logo_bb(t, 40),
			"#f59e0b" if t.user_controlled else "white",
			"YOU ARE ON THE CLOCK" if t.user_controlled else ("On the clock: " + UiKit.esc(t.name)),
			d.round_of(d.next_pick), d.next_pick + 1, d.order.size()]
		var head_row := pages._row(16)
		head_row.add_child(_draft_clock(d, refresh))
		var head_rt := UiKit.rich(head, 16)
		head_rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head_rt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head_row.add_child(head_rt)
		var pause_btn := UiKit.button("Resume Draft" if pages._draft_paused else "Pause Draft", func():
			pages._draft_paused = not pages._draft_paused
			pages.hub.app.toast("Draft paused - the clock is stopped." if pages._draft_paused else "Draft resumed.")
			refresh.call())
		pause_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head_row.add_child(pause_btn)
		v.add_child(head_row)
		if pages._draft_paused:
			v.add_child(UiKit.label("PAUSED  -  the clock is stopped and no team will pick until you resume.", 15, UiKit.ACCENT))
		var actions := pages._row()
		if t.user_controlled:
			actions.add_child(UiKit.button("Auto-Set picks", func():
				var p := d.ai_pick()
				pages.hub.app.toast("You select %s (%s). He joins your Green Team." % [p.soldier.full_name(), Scheme.ROLE_NAMES[p.listed_role]])
				pages.hub.app.stamp("Drafted", p.soldier.full_name())
				_after_pick()
				refresh.call()))
		else:
			var user_left := false
			for i in range(d.next_pick, d.order.size()):
				if d.order[i] == user:
					user_left = true
			actions.add_child(UiKit.button("Sim to next pick", func():
				var p := d.ai_pick()
				if p != null:
					pages.hub.app.toast("%s select %s (%s)." % [t.name, p.soldier.full_name(), Scheme.ROLE_NAMES[p.listed_role]])
				_after_pick()
				refresh.call()))
			actions.add_child(UiKit.button("Sim to my pick" if user_left else "Sim rest of draft", func():
				var made := d.sim_to_user()
				pages.hub.app.toast("%d picks made." % made.size())
				_after_pick()
				refresh.call()))
		actions.add_child(UiKit.button("Scouting", pages.hub.open_scouting))
		actions.add_child(UiKit.button("Mock Draft", pages.hub.open_mock_draft))
		v.add_child(actions)
		if t.user_controlled:
			v.add_child(_filter_row("Draft Room", draft_room))
			var avail := _sorted_prospects(_filtered(d.available()))
			v.add_child(pages._section("AVAILABLE PROSPECTS  -  click a column to sort"))
			var rows := pages._vbox(4)
			rows.add_child(_prospect_header(refresh))
			for p in avail:
				var pick := p
				rows.add_child(_prospect_row(p, "Draft", true, func():
					d.make_pick(pick)
					pages.hub.app.toast("You select %s (%s). He joins your Green Team." % [pick.soldier.full_name(), Scheme.ROLE_NAMES[pick.listed_role]])
					pages.hub.app.stamp("Drafted", pick.soldier.full_name())
					_after_pick()
					refresh.call()))
			v.add_child(rows)
	else:
		return draft_recap(d)

	v.add_child(pages._section("DRAFT ORDER"))
	var rows: Array = []
	var hl := {}
	var colors := {}
	var by_pick := {}
	for p in d.picks():
		by_pick[p.pick_number] = p
	for i in d.order.size():
		var team: Team = d.order[i]
		var p: Prospect = by_pick.get(i + 1)
		var sel := "-"
		var pos := ""
		var proj := ""
		var age := ""
		var grade := ""
		var home := ""
		if p != null:
			sel = p.soldier.full_name()
			pos = Scheme.ROLE_NAMES[p.listed_role]
			proj = Draft.projection_text(p.projected_rank)
			age = str(p.soldier.age)
			grade = p.scout_grade()
			home = p.soldier.home_state
		elif i == d.next_pick:
			sel = "ON THE CLOCK"
		rows.append([i + 1, team, d.round_of(i), sel, pos, age, grade, proj, home, Scheme.ROLE_NAMES[Draft.weakest_role(team)]])
		var cc := {}
		if grade != "":
			cc[6] = FranchisePages.AREA_COLORS.get(grade.trim_suffix("?"), UiKit.TEXT)
		cc[9] = UiKit.MUTED
		if team.user_controlled:
			hl[i] = UiKit.MINE
		if i == d.next_pick and not d.is_complete():
			cc[3] = UiKit.ACCENT
		colors[i] = cc
	v.add_child(UiKit.table(["PICK", "TEAM", "RD", "SELECTION", "POS", "AGE", "GRADE", "PROJ", "HOME", "TEAM NEED"], rows,
		[50, 260, 40, 300, 120, 60, 80, 150, 80, 140], hl, colors,
		func(i: int):
			var p: Prospect = by_pick.get(i + 1)
			if p != null:
				pages.hub.open(p.soldier.full_name(), func(): return prospect(p))))
	return v


func mock_draft() -> Control:
	var s := pages._season()
	var d := s.draft
	var v := pages._vbox(12)
	var basis := "the real draft order" if d.is_started() else "current standings"
	v.add_child(UiKit.rich("[font_size=22][color=white]%d MOCK DRAFT[/color][/font_size]     based on %s and the league's big board" % [d.year, basis], 16))
	var nav := pages._row()
	nav.add_child(UiKit.button("Scouting", pages.hub.open_scouting, 15))
	nav.add_child(UiKit.button("Draft Room", pages.hub.open_draft_room, 15))
	nav.add_child(_fav_toggle("Mock Draft", mock_draft))
	v.add_child(nav)
	var mock := d.mock(s.mock_pick_order())
	if pages.favorites_only:
		mock = mock.filter(func(e): return (e["prospect"] as Prospect).favorite)
	if mock.is_empty():
		v.add_child(UiKit.label("None of your favorites are projected to go." if pages.favorites_only and not d.is_complete() else "The draft is over.", 18))
		return v
	var rows: Array = []
	var hl := {}
	for i in mock.size():
		var e: Dictionary = mock[i]
		var team: Team = e["team"]
		var p: Prospect = e["prospect"]
		var need := " (need)" if Draft.need_bonus(team, p) > 0.0 else ""
		rows.append([e["pick"], team.name, (int(e["pick"]) - 1) / pages._season().league.teams.size() + 1,
			("★ " if p.favorite else "") + p.soldier.full_name(), Scheme.ROLE_NAMES[p.listed_role] + need, Draft.projection_text(p.projected_rank),
			"%d/%d" % [p.points, Draft.MAX_POINTS_PER_PROSPECT]])
		if team.user_controlled:
			hl[i] = UiKit.MINE
	v.add_child(UiKit.table(["PICK", "TEAM", "RD", "PROSPECT", "POS", "PROJ", "SCOUTED"], rows, [50, 240, 40, 220, 150, 120, 90], hl, {},
		func(i: int):
			var p: Prospect = mock[i]["prospect"]
			pages.hub.open(p.soldier.full_name(), func(): return prospect(p))))
	return v


## One prospect news story. With `clickable`, the panel opens the prospect.
func _story_panel(n: Dictionary, clickable: bool, compact := false) -> Control:
	var p: Prospect = n["prospect"]
	var tag: Array = {&"rising": ["STOCK UP", UiKit.GOOD], &"falling": ["STOCK DOWN", UiKit.BAD]}.get(n["kind"], ["SCOUTING NOTE", UiKit.INFO])
	var txt := "[color=%s]%s[/color]   [color=#8b97ab]%s  -  %s, %s  -  proj. %s[/color]\n[color=white]%s[/color]" % [
		UiKit.hex(tag[1]), tag[0], pages._season().week_label(n["week"]), Scheme.ROLE_NAMES[p.listed_role], "age %d" % p.soldier.age,
		Draft.projection_text(p.projected_rank), UiKit.esc(n["text"])]
	if not clickable:
		var pn := UiKit.panel(UiKit.PANEL, 8)
		pn.add_child(UiKit.rich(txt, 16))
		return pn
	var b := Button.new()
	UiKit.style_button(b, UiKit.PANEL, UiKit.ACCENT, 8)
	b.custom_minimum_size = Vector2(0, 62) if compact else Vector2(1000, 64)
	var r := UiKit.rich(txt, 16)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.offset_left = 14
	r.offset_top = 8
	r.offset_right = -14
	b.add_child(r)
	b.pressed.connect(func(): pages.hub.open(p.soldier.full_name(), func(): return prospect(p)))
	return b


## Draft recap: every pick with ratings and potential revealed, plus each prospect's hidden
## archetype (phenom, blue chip, specialist) and steals/reaches versus his real value.
func draft_recap(d: Draft) -> Control:
	var s := pages._season()
	var user := s.user_team()
	var v := pages._vbox(12)
	var picks := d.picks()
	var mine := picks.filter(func(p: Prospect): return p.drafted_by == user)
	v.add_child(UiKit.rich("[font_size=26][color=white]%d DRAFT RECAP[/color][/font_size]     %d picks" % [
		d.year, picks.size()], 16))
	var nav := pages._row()
	if s.phase == Season.PHASE_OFFSEASON and s.offseason_stage == Season.OFF_DRAFT:
		nav.add_child(UiKit.action_button("Roster review  >>", pages.hub.advance, 18))
	nav.add_child(UiKit.button("Roster", func(): pages.hub.open("Roster", pages.roster), 18))
	v.add_child(nav)
	# Real value ranks (what the board should have been), for steals and reaches.
	var by_value: Array = picks.duplicate()
	by_value.sort_custom(func(a: Prospect, b: Prospect): return Draft.true_value(a) > Draft.true_value(b))
	var value_rank := {}
	for i in by_value.size():
		value_rank[by_value[i]] = i + 1
	var tag_of := func(p: Prospect) -> Array:
		var label := Draft.standout_label(p)
		if label != "":
			return [label, UiKit.ACCENT if p.phenom else (UiKit.GOOD if p.standout in [&"blue_chip", &"generational"] else UiKit.INFO)]
		var diff: int = p.pick_number - int(value_rank[p])
		if diff >= 6:
			return ["STEAL", UiKit.GOOD]
		if diff <= -8:
			return ["REACH", UiKit.BAD]
		return ["", UiKit.MUTED]
	if not mine.is_empty():
		var parts: PackedStringArray = []
		for p in mine:
			parts.append("%s (%s, %d OVR, %s POT)" % [p.soldier.full_name(), Scheme.ROLE_NAMES[p.listed_role], p.soldier.best_ovr(), pages.pot_dev_text(p.soldier)])
		var yours := UiKit.label("YOUR CLASS:  " + ",   ".join(parts), 16, UiKit.ACCENT)
		yours.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(yours)
	var headers: Array = ["PICK", "RD", "TEAM", "PLAYER", "POS", "AGE", "OVR", "POT"]
	var widths: Array = [44, 30, 84, 200, 90, 40, 46, 40]
	for g in Stats.GROUP_ORDER:
		headers.append(FranchisePages.RECAP_GROUP_ABBREV[g])
		widths.append(44)
	headers.append_array(["PROJ", "NOTE"])
	widths.append_array([96, 190])
	var rows: Array = []
	var colors := {}
	var hl := {}
	for i in picks.size():
		var p: Prospect = picks[i]
		var so := p.soldier
		var tag: Array = tag_of.call(p)
		var row: Array = [p.pick_number, d.round_of(p.pick_number - 1), p.drafted_by, so.full_name(),
			Scheme.ROLE_NAMES[p.listed_role], so.age, so.best_ovr(), pages.pot_dev_text(so)]
		var c := {6: UiKit.ovr_color(so.best_ovr()), 7: pages.potential_color(so.potential_grade())}
		for gi in Stats.GROUP_ORDER.size():
			var gr := so.group_rating(Stats.GROUP_ORDER[gi])
			row.append(gr)
			c[8 + gi] = UiKit.ovr_color(gr)
		row.append(Draft.projection_text(p.projected_rank))
		row.append(tag[0])
		c[row.size() - 1] = tag[1]
		rows.append(row)
		colors[i] = c
		if p.drafted_by == user:
			hl[i] = UiKit.MINE
	v.add_child(UiKit.table(headers, rows, widths, hl, colors, func(i: int): pages.open_player(picks[i].soldier)))
	return v
