class_name RosterPages
extends RefCounted
## RosterPages: functions split out of franchise_pages.gd unchanged (see that file). `pages` is the original object.

var pages: FranchisePages

func roster() -> Control:
	return _roster_table(null, func(): pages.hub.page_refresh("Roster", roster))


## Team > Green Team: the development roster (roster-style table) with Call Up buttons, the
## injured list's replacement options and active injury replacements.
func green_team() -> Control:
	var s := pages._season()
	var team := s.user_team()
	var rebuild := func(): pages.hub.page_refresh("Green Team", green_team)
	var mode := &"green"
	var v := pages._vbox()
	# The intro paragraph that used to sit here is stashed in HelpText ("team.green_team.intro").
	var err := GreenTeam.user_error(team)
	if err != "":
		v.add_child(UiKit.label(err, 16, UiKit.BAD))
	# Injury list: replacements wanted / in place.
	if s.phase != Season.PHASE_OFFSEASON:
		for inj in GreenTeam.coverable(team):
			var row := pages._row(12)
			row.add_child(UiKit.rich("[color=#ef4444]INJURED[/color]  [color=white]%s[/color] (%s, %d wks) has no replacement." % [
				UiKit.esc(inj.display_name()), inj.injury_name, inj.injury_weeks], 16))
			var who: Soldier = inj
			var b := UiKit.button("Bring Up Injury Replacement", func(): confirm_cover(who, rebuild), 15)
			b.disabled = team.green_team.all(func(x: Soldier): return GreenTeam.cover_error(s, team, who, x) != "")
			if b.disabled:
				b.tooltip_text = "No Green Team player can cover (injured or send-down already used)."
			row.add_child(b)
			v.add_child(row)
		for c in team.covers():
			var row := pages._row(12)
			var inj := GreenTeam.covered(team, c)
			row.add_child(UiKit.rich("[color=#38bdf8]INJ REPLACEMENT[/color]  [color=white]%s[/color] is up for %s%s. He goes back down when %s returns (uses his send-down)." % [
				UiKit.esc(c.display_name()), UiKit.esc(inj.display_name()) if inj != null else "an injured teammate",
				" (%d wks left)" % inj.injury_weeks if inj != null else "", "he" if inj != null else "the player"], 16))
			var who: Soldier = c
			var b := UiKit.button("Keep Up for Good", func(): confirm_convert(who, rebuild), 15)
			var cerr := GreenTeam.convert_error(s, team, c)
			b.disabled = cerr != ""
			b.tooltip_text = cerr
			row.add_child(b)
			v.add_child(row)
	if team.green_team.is_empty():
		v.add_child(UiKit.label("The Green Team is empty. Draft picks land here.", 18, UiKit.MUTED))
		return v
	var list := _sorted(team.green_team, mode, team)
	var pane := _player_pane()
	v.add_child(pane)
	_fill_pane(pane, list[0], team)
	var table := pages._vbox(4)
	table.add_child(_sort_header(mode, _roster_cols(mode), rebuild))
	for so in list:
		var line := pages._row(8)
		line.add_child(_roster_row(team, so, mode, pane))
		var who: Soldier = so
		var b := UiKit.action_button("Call Up", func(): confirm_call_up(who, rebuild), 15)
		b.custom_minimum_size = Vector2(110, 54)
		var cerr := GreenTeam.call_up_error(s, team, so)
		b.disabled = cerr != ""
		b.tooltip_text = cerr
		line.add_child(b)
		table.add_child(line)
	v.add_child(table)
	return v


## "Call up X?" with what it means: his deal now, the end-of-season negotiation and his send-down.
func confirm_call_up(so: Soldier, after: Callable) -> void:
	var s := pages._season()
	var team := s.user_team()
	var lines: PackedStringArray = []
	var ask := GreenTeam.projected_ask(so)
	var yrs := Contracts.preferred_years(so)
	if s.phase == Season.PHASE_OFFSEASON and so.contract != null and so.contract.green and not so.contract.is_expiring() and not so.callup_pending:
		lines.append("Offseason call-up: he signs his first pro contract now at [color=white]%s x %d yr%s[/color]." % [Contracts.money(ask), yrs, "" if yrs == 1 else "s"])
	elif so.contract != null and so.contract.green:
		lines.append("He keeps his [color=white]%s[/color] Green Team deal for the rest of this season." % Contracts.money(so.contract.salary))
		lines.append("At season's end he must be re-signed in the [color=white]Call-Ups[/color] section of Re-sign Players (projected ask [color=white]%s / yr[/color]) or he leaves in free agency. That applies even if you send him back down." % Contracts.money(ask))
	else:
		lines.append("He keeps his current contract.")
	if so.send_down_used:
		lines.append("[color=#f59e0b]He has already used his one send-down: once he's up, he can't go back to the Green Team.[/color]")
	elif GreenTeam.send_down_tag(s, team, so) == "AVAIL":
		lines.append("Sending him back down later uses his [color=white]one send-down[/color]. After that he can never go back.")
	lines.append("He takes a main-roster spot (%d / %d after this call-up)." % [team.roster_count() + 1, Team.ROSTER_SIZE])
	if s.phase == Season.PHASE_OFFSEASON and team.roster_count() + 1 > Team.ROSTER_SIZE:
		lines.append("[color=#f59e0b]No roster limit in the offseason, but you must be back to %d before Week 1.[/color]" % Team.ROSTER_SIZE)
	pages._confirm_modal(_confirm_body("CALL UP %s?" % so.full_name().to_upper(), lines), "Call Up", func():
		var err := GreenTeam.call_up(s, team, so)
		pages.hub.app.toast(err if err != "" else "%s called up to the main roster." % so.full_name())
		if err == "":
			pages.hub.app.stamp("Called up", so.full_name())
		after.call())


## "Send down X?": uses his one send-down; he keeps any call-up negotiation.
func confirm_send_down(so: Soldier, after: Callable) -> void:
	var s := pages._season()
	var team := s.user_team()
	var lines: PackedStringArray = []
	lines.append("This uses his [color=white]one send-down[/color]. He can never be sent down again.")
	if so.callup_pending:
		lines.append("He was called up this season, so you still negotiate with him at season's end (Call-Ups) or he leaves in free agency.")
	lines.append("Being sent down costs him morale (%d)." % roundi(GreenTeam.SEND_DOWN_MORALE))
	if s.phase != Season.PHASE_OFFSEASON and team.green_team.size() >= Team.GREEN_SIZE:
		lines.append("[color=#f59e0b]The Green Team will be over its limit (%d / %d) until you call someone up.[/color]" % [team.green_team.size() + 1, Team.GREEN_SIZE])
	elif team.green_team.size() >= Team.GREEN_SIZE:
		lines.append("[color=#f59e0b]Your Green Team will have %d players. Get it back to %d (call up or release) before Week 1.[/color]" % [team.green_team.size() + 1, Team.GREEN_SIZE])
	pages._confirm_modal(_confirm_body("SEND DOWN %s?" % so.full_name().to_upper(), lines), "Send Down", func():
		var err := GreenTeam.send_down(s, team, so)
		pages.hub.app.toast(err if err != "" else "%s sent down to the Green Team." % so.full_name())
		after.call())


## "Sign X to the Green Team?": a free agent joins on a Green Team deal at once (offseason only).
func confirm_green_sign(so: Soldier, after: Callable) -> void:
	var s := pages._season()
	var team := s.user_team()
	var lines: PackedStringArray = []
	lines.append("He signs a one-year [color=white]%s Green Team deal[/color] right away - no negotiation." % Contracts.money(Contracts.green_salary_for(so)))
	lines.append("He develops on the Green Team (%sx XP, weekly reps) and can be called up any time." % str(GreenTeam.XP_MULT))
	if team.green_team.size() >= Team.GREEN_SIZE:
		lines.append("[color=#f59e0b]Your Green Team will have %d players. Get it back to %d (call up or release) before Week 1.[/color]" % [team.green_team.size() + 1, Team.GREEN_SIZE])
	pages._confirm_modal(_confirm_body("SIGN %s TO THE GREEN TEAM?" % so.full_name().to_upper(), lines), "Sign", func():
		var err := GreenTeam.sign(s, team, so)
		pages.hub.app.toast(err if err != "" else "%s signed to your Green Team." % so.full_name())
		if err == "":
			pages.hub.app.stamp("Signed", so.full_name() + "  -  Green Team")
		after.call())


## Pick a Green Team player to cover for `injured`, with the injury-replacement rules.
func confirm_cover(injured: Soldier, after: Callable) -> void:
	var s := pages._season()
	var team := s.user_team()
	var options: Array = team.green_team.filter(func(x: Soldier): return GreenTeam.cover_error(s, team, injured, x) == "")
	if options.is_empty():
		pages.hub.app.toast("No Green Team player can cover for %s." % injured.full_name())
		return
	options.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr())
	var lines: PackedStringArray = [
		"He stays up while %s is on the injured list and [color=white]doesn't count[/color] against the %d-man roster." % [injured.full_name(), Team.ROSTER_SIZE],
		"When %s is healthy he goes back down automatically: no new contract, but it [color=white]uses his one send-down[/color]." % injured.short_name(),
		"Want him to stay? Keep him up for good before then (a regular call-up)."]
	var body := _confirm_body("INJURY REPLACEMENT FOR %s" % injured.full_name().to_upper(), lines)
	var pick := OptionButton.new()
	pick.custom_minimum_size = Vector2(420, 44)
	UiKit.style_button(pick)
	for o: Soldier in options:
		pick.add_item("%s  -  %s  OVR %d  POT %s" % [o.display_name(), Scheme.ROLE_NAMES[Scheme.best_role(o.stats)], o.best_ovr(), o.potential_text()])
	body.add_child(pick)
	pages._confirm_modal(body, "Bring Him Up", func():
		var so: Soldier = options[maxi(0, pick.selected)]
		var err := GreenTeam.cover(s, team, injured, so)
		pages.hub.app.toast(err if err != "" else "%s is up as %s's injury replacement." % [so.full_name(), injured.short_name()])
		after.call())


## Turn an injury replacement into a full call-up.
func confirm_convert(so: Soldier, after: Callable) -> void:
	var s := pages._season()
	var team := s.user_team()
	var lines: PackedStringArray = [
		"He stays on the main roster for good and takes a roster spot (%d / %d after this)." % [team.roster_count() + 1, Team.ROSTER_SIZE],
		"His send-down stays unused, but he joins the [color=white]Call-Ups[/color] negotiation at season's end (projected ask [color=white]%s / yr[/color]) or leaves in free agency." % Contracts.money(GreenTeam.projected_ask(so))]
	pages._confirm_modal(_confirm_body("KEEP %s UP?" % so.full_name().to_upper(), lines), "Keep Him Up", func():
		var err := GreenTeam.convert_cover(s, team, so)
		pages.hub.app.toast(err if err != "" else "%s is now a full call-up." % so.full_name())
		after.call())


func _confirm_body(title: String, lines: PackedStringArray) -> VBoxContainer:
	var v := pages._vbox(10)
	v.custom_minimum_size.x = 620
	v.add_child(UiKit.label(title, 22, Color.WHITE))
	for l in lines:
		var r := UiKit.rich("•  " + l, 16)
		r.custom_minimum_size.x = 620
		v.add_child(r)
	return v


func progression() -> Control:
	var root := pages._vbox(8)
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_progression(root)
	return root


## (Re)builds the page in place, so selecting a soldier or spending SP keeps the scroll position.
## `focus_group` refocuses that group's row afterwards (keyboard / gamepad spending).
func _build_progression(root: VBoxContainer, focus_group: StringName = &"") -> void:
	var rebuilt := root.has_meta(&"built")
	root.set_meta(&"built", true)
	for c in root.get_children():
		root.remove_child(c)
		c.queue_free()
	var team := pages._season().user_team()
	var eligible: Array = team.org().filter(func(x: Soldier): return Progression.can_level_up(x))
	eligible.sort_custom(func(a: Soldier, b: Soldier):
		return a.skill_points > b.skill_points if a.skill_points != b.skill_points else a.id < b.id)
	var ready_n := eligible.filter(func(x: Soldier): return Progression.can_level_up(x)).size()
	var actions := pages._row()
	var auto := UiKit.button("Auto-Set all (%d can level up)" % ready_n, func():
		var raised := 0
		var players := 0
		for s in team.org():
			if s.skill_points <= 0:
				continue
			var groups: Array = Progression.auto_spend(s, _row_role(team, s))
			if not groups.is_empty():
				players += 1
				raised += groups.size()
		pages.hub.app.toast("Auto-progressed %d players (%d group upgrades)." % [players, raised] if players > 0 else "No skill points could be spent.")
		_build_progression(root))
	auto.disabled = ready_n == 0
	actions.add_child(auto)
	root.add_child(actions)
	if eligible.is_empty():
		# Spent out from this screen: nothing left to do here, so close it.
		if rebuilt:
			pages.hub.call_deferred("go_back")
		root.add_child(UiKit.label("No one can level up right now. Matches and weekly training earn XP; every level banks %d skill points." %
			Progression.SKILL_POINTS_PER_LEVEL, 18, UiKit.MUTED))
		return
	var sel: Soldier = eligible[0]
	for s in eligible:
		if s.id == pages._prog_sel_id:
			sel = s
	pages._prog_sel_id = sel.id

	var h := pages._row(20)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list := pages._vbox(6)
	list.custom_minimum_size.x = 430
	list.add_child(UiKit.label("READY TO LEVEL UP  (%d)" % ready_n, 13, UiKit.MUTED))
	# Only this list scrolls; the detail pane on the right is sized to fit the screen.
	var list_scroll := ScrollContainer.new()
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_scroll.custom_minimum_size.x = 446
	list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_scroll.follow_focus = true
	list_scroll.add_child(list)
	var detail := _player_pane()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var ctx := {"root": root, "detail": detail, "team": team, "rows": {}}
	for s in eligible:
		var row := _progression_list_row(s, ctx)
		ctx["rows"][s.id] = row
		list.add_child(row)
	_progression_select(ctx, sel)
	h.add_child(list_scroll)
	h.add_child(detail)
	root.add_child(h)
	if focus_group != &"":
		for b in detail.find_children("*", "Button", true, false):
			if b.get_meta(&"prog_group", &"") == focus_group and not b.disabled:
				b.call_deferred("grab_focus")


func _progression_soldier(ctx: Dictionary) -> Soldier:
	for s in ctx["team"].roster:
		if s.id == pages._prog_sel_id:
			return s
	return null


## Makes `s` the selected soldier: highlights his list row and shows him on the right.
func _progression_select(ctx: Dictionary, s: Soldier) -> void:
	pages._prog_sel_id = s.id
	for id in ctx["rows"]:
		UiKit.style_button(ctx["rows"][id], UiKit.ACCENT.darkened(0.65) if id == s.id else UiKit.PANEL, UiKit.ACCENT, 6, false)
	_fill_progression(ctx["detail"], s, ctx)


## One soldier in the left list: name / role, OVR, POT and banked SP. Hover previews him on the
## right; click or focus selects him (no hover preview, so the list stays easy to navigate).
func _progression_list_row(s: Soldier, ctx: Dictionary) -> Button:
	var team: Team = ctx["team"]
	var b := Button.new()
	UiKit.style_button(b, UiKit.PANEL, UiKit.ACCENT, 6)
	b.custom_minimum_size = Vector2(430, 56)
	b.set_meta(&"prog_sid", s.id)
	b.pressed.connect(func(): _progression_select(ctx, s))
	b.focus_entered.connect(func(): _progression_select(ctx, s))
	var hb := pages._row(14)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 14
	hb.offset_right = -14
	hb.offset_top = 4
	hb.offset_bottom = -4
	b.add_child(hb)
	var who := pages._two_lines(s.display_name(), Color.WHITE, Scheme.ROLE_NAMES[Scheme.best_role(s.stats)], 200)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(who)
	hb.add_child(_ovr_cell(_row_ovr(team, s), 0, 44, 22))
	hb.add_child(_pot_cell(s, 56, 22, 8.0))
	hb.add_child(pages._two_lines(str(s.skill_points), UiKit.INFO, "SP", 44, 22))
	return b


## Fills the right-hand panel: who he is, then one clickable cap-bar row per stat group.
func _fill_progression(pane: Control, s: Soldier, ctx: Dictionary) -> void:
	if not is_instance_valid(pane) or pane.get_meta(&"sid", -1) == s.id:
		return
	var team: Team = ctx["team"]
	pane.set_meta(&"sid", s.id)
	for c in pane.get_children():
		pane.remove_child(c)
		c.queue_free()
	var v := pages._vbox(8)
	var head := pages._row(16)
	head.add_child(Portrait.new(s, 84, team.color, team))
	var mid := pages._vbox(2)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mid.add_child(UiKit.label(s.full_name().to_upper(), 15, UiKit.ACCENT))
	mid.add_child(UiKit.label(("\"%s\"" % s.callsign.to_upper()) if s.callsign != "" else s.last_name.to_upper(), 28, Color.WHITE))
	var slot := team.slot_of(s)
	var where := "Green Team" if team.green_team.has(s) else ("Starting " + team.scheme.label_for_slot(slot) if slot != &"" else "Bench")
	mid.add_child(UiKit.label("%s   ·   AGE %d   ·   %s" % [Scheme.ROLE_NAMES[Scheme.best_role(s.stats)].to_upper(), s.age, where.to_upper()], 15, UiKit.MUTED))
	var facts := pages._row(24)
	var role := _row_role(team, s)
	var ovr := _row_ovr(team, s)
	facts.add_child(_fact_box("OVR", "[color=%s]%d[/color]%s" % [UiKit.hex(UiKit.ovr_color(ovr)), ovr, pages.delta_bb(s.morale_ovr_delta(role), 16)], false))
	facts.add_child(_fact_box("POT", pages.pot_bb(s), false))
	facts.add_child(pages._fact_box_ctrl("DEV", DevInsignia.make(s.dev, 13.0), false))
	facts.add_child(_fact_box("SKILL POINTS", "[color=%s]%d[/color]" % [UiKit.hex(UiKit.INFO), s.skill_points], false))
	mid.add_child(facts)
	head.add_child(mid)
	v.add_child(head)
	var xp: Array = Progression.xp_progress(s)
	v.add_child(pages._meter("XP", float(xp[0]), float(xp[1]), UiKit.INFO, "%d / %d to the next +%d SP" % [xp[0], xp[1], Progression.SKILL_POINTS_PER_LEVEL]))
	for g in Stats.GROUP_ORDER:
		v.add_child(_progression_group_row(s, g, ctx))
	pane.add_child(v)


## A stat group: the 0-99 cap bar (cap labelled above it) over the group name, rating and cost.
## Upgradable rows glow on hover and spend one +1 per click.
func _progression_group_row(s: Soldier, g: StringName, ctx: Dictionary) -> Control:
	var gr := s.group_rating(g)
	var upgradable := Stats.UPGRADABLE_GROUPS.has(g)
	var capped := Progression.is_capped(s, g)
	var cost := Progression.upgrade_cost(s, g)
	var b := Button.new()
	UiKit.style_button(b, UiKit.PANEL_HI, UiKit.ACCENT, 8, false)
	b.custom_minimum_size.y = 52
	b.disabled = not Progression.can_upgrade(s, g)
	b.set_meta(&"prog_group", g)
	var box := pages._vbox(1)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 16
	box.offset_right = -16
	box.offset_top = 4
	box.offset_bottom = -4
	b.add_child(box)
	var bar := CapBar.new(gr, s.group_cap(g) if upgradable else -1, UiKit.ovr_color(gr))
	box.add_child(bar)
	var line := pages._row(14)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title := UiKit.label(Stats.GROUP_LABELS[g].to_upper(), 17, Color.WHITE if upgradable else UiKit.MUTED)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(title)
	var val := UiKit.label(str(gr), 22, UiKit.ovr_color(gr))
	val.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(val)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(spacer)
	var note: String
	var note_color := UiKit.MUTED
	if not upgradable:
		note = "AGE / INJURIES ONLY"
	elif capped:
		note = "CAPPED"
		note_color = UiKit.ACCENT
	elif s.skill_points < cost:
		note = "+1  ·  NEED %d SP" % cost
	else:
		note = "+1  ·  %d SP" % cost
		note_color = UiKit.INFO
	var nl := UiKit.label(note, 16, note_color)
	nl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(nl)
	box.add_child(line)
	if b.disabled:
		return b
	b.mouse_entered.connect(func(): bar.preview = true)
	b.focus_entered.connect(func(): bar.preview = true)
	b.mouse_exited.connect(func(): bar.preview = b.has_focus())
	b.focus_exited.connect(func(): bar.preview = false)
	b.pressed.connect(func():
		var gains := Progression.upgrade_group(s, g)
		if not gains.is_empty():
			var parts: PackedStringArray = []
			for st in gains:
				if gains[st] > 0:
					parts.append("%s +%d" % [Stats.ABBREV[st], gains[st]])
			pages.hub.app.toast("%s: %s %d  (%s)" % [s.display_name(), Stats.GROUP_LABELS[g], s.group_rating(g), ", ".join(parts)])
		pages._prog_sel_id = s.id
		_build_progression(ctx["root"], g))
	return b


func _sort_state(mode: StringName) -> Array:
	return pages._sort.get(mode, FranchisePages.DEFAULT_SORT[mode])


func _set_sort(mode: StringName, key: StringName) -> void:
	var cur := _sort_state(mode)
	if cur[0] == key:
		pages._sort[mode] = [key, not cur[1]]
	else:
		# Names and lineup slots read best ascending; everything else best-first.
		pages._sort[mode] = [key, not (key in [&"name", &"slot", &"age", &"team", &"role", &"div", &"rank", &"best"])]


func _sort_value(s: Soldier, key: StringName, team: Team) -> Variant:
	match key:
		&"name": return s.last_name + " " + s.first_name
		&"age": return s.age
		&"pot": return s.potential_sort_key()
		&"ovr": return _row_ovr(team, s)
		&"slot": return _slot_order(team, s) if team != null else 0
		&"morale": return s.morale
		&"reps": return s.reps
		&"gseason": return s.green_seasons * 10 + (2 if s.trade_request else (1 if team != null and GreenTeam.is_frustrated(team, s) else 0))
		&"down": return 0 if s.send_down_used else (1 if GreenTeam.send_down_tag(pages._season(), team, s) == "-" else 2)
		&"fatigue": return s.fatigue
		&"asking": return Contracts.asking(s, Contracts.preferred_years(s))
		&"offers": return pages._season().fa.offers_for(s).size()
		&"salary": return s.contract.salary if s.contract != null else 0
		&"years": return s.contract.years if s.contract != null else -1
		&"total": return s.contract.remaining_value() if s.contract != null else 0
		&"dead": return Contracts.dead_money_if_released(s)
		&"role": return Scheme.ROLE_NAMES[Scheme.best_role(s.stats)]
		&"status":
			var camp := pages._season().camp
			return 2 if s.is_injured() else (1 if camp != null and camp.results.values().any(func(r): return r.has(s.id)) else 0)
	if Stats.ALL.has(key):
		return s.stats[key]
	if Stats.GROUP_ORDER.has(key):
		return s.group_rating(key)
	return 0


func _sorted(list: Array, mode: StringName, team: Team) -> Array:
	var st := _sort_state(mode)
	var key: StringName = st[0]
	var desc: bool = st[1]
	var out := list.duplicate()
	out.sort_custom(func(a: Soldier, b: Soldier):
		var va: Variant = _sort_value(a, key, team)
		var vb: Variant = _sort_value(b, key, team)
		if va == vb:
			return a.id < b.id
		return va > vb if desc else va < vb)
	return out


## A sortable header row: one flat button per column; the active column shows an arrow.
## `cols` entries are [title, min width, sort key (optional), stretch ratio (optional: the column then fills spare width)].
## `right_pad` leaves room on the right for controls the rows have after the columns.
func _sort_header(mode: StringName, cols: Array, rebuild: Callable, right_pad := 0) -> Control:
	var panel := PanelContainer.new()
	var sb := UiKit.flat(UiKit.PANEL_HI, 4)
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	sb.content_margin_left = 14
	sb.content_margin_right = right_pad
	panel.add_theme_stylebox_override("panel", sb)
	var hb := pages._row(FranchisePages.PCOL_SEP)
	var st := _sort_state(mode)
	for c in cols:
		var key: StringName = c[2] if c.size() > 2 else &""
		var active: bool = key != &"" and st[0] == key
		var b := Button.new()
		b.text = c[0] + ((" ▼" if st[1] else " ▲") if active else "")
		b.flat = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.custom_minimum_size = Vector2(c[1], 30)
		if c.size() > 3:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.size_flags_stretch_ratio = c[3]
		b.add_theme_font_size_override("font_size", 15)
		b.add_theme_color_override("font_color", UiKit.ACCENT if active else UiKit.MUTED)
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		b.add_theme_color_override("font_focus_color", Color.WHITE)
		b.add_theme_stylebox_override("focus", UiKit.flat(Color.TRANSPARENT, 4, 2, UiKit.ACCENT))
		for state in ["normal", "hover", "pressed"]:
			var f := UiKit.flat(Color.TRANSPARENT if state == "normal" else UiKit.LINE, 4)
			f.content_margin_left = 0
			f.content_margin_right = 0
			f.content_margin_top = 2
			f.content_margin_bottom = 2
			b.add_theme_stylebox_override(state, f)
		b.set_meta(&"skip_autofocus", true)
		if key == &"":
			b.disabled = true
			b.add_theme_color_override("font_disabled_color", UiKit.MUTED)
			b.add_theme_stylebox_override("disabled", UiKit.flat(Color.TRANSPARENT, 4))
		else:
			b.pressed.connect(func():
				_set_sort(mode, key)
				rebuild.call())
		hb.add_child(b)
	panel.add_child(hb)
	return panel


func _roster_table(team: Team = null, rebuild := Callable()) -> Control:
	if team == null:
		team = pages._season().user_team()
	var mode := &"roster"
	var v := pages._vbox()
	var list := _sorted(team.roster, mode, team)
	var pane := _player_pane()
	v.add_child(pane)
	if not list.is_empty():
		_fill_pane(pane, list[0], team)
	var table := pages._vbox(2)
	table.add_child(_sort_header(mode, _roster_cols(mode), rebuild if rebuild.is_valid() else func(): pass))
	for s in list:
		table.add_child(_roster_row(team, s, mode, pane))
	v.add_child(table)
	return v


func _roster_cols(mode: StringName) -> Array:
	var cols := [["SOLDIER", FranchisePages.RCOL_NAME, &"name"], ["AGE", FranchisePages.RCOL_AGE, &"age"], ["POT", FranchisePages.RCOL_POT, &"pot"], ["OVR", FranchisePages.RCOL_OVR, &"ovr"]]
	for g in Stats.GROUP_ORDER:
		cols.append([Stats.GROUP_LABELS[g].to_upper().left(4) if mode == &"green" else Stats.GROUP_LABELS[g].to_upper(), FranchisePages.RCOL_GROUP_NARROW if mode == &"green" else FranchisePages.RCOL_GROUP, g])
	match mode:
		&"fa":
			cols.append(["ASKING", FranchisePages.RCOL_CONTRACT, &"asking"])
			cols.append(["OFFERS", FranchisePages.RCOL_OFFERS, &"offers"])
		&"green":
			cols.append(["REPS", FranchisePages.RCOL_REPS, &"reps"])
			cols.append(["MORALE", FranchisePages.RCOL_MORALE, &"morale"])
			cols.append(["SEASON / STATUS", FranchisePages.RCOL_STATUS, &"gseason"])
		_:
			cols.append(["MORALE", FranchisePages.RCOL_MORALE, &"morale"])
			cols.append(["SLOT / STATUS", FranchisePages.RCOL_STATUS, &"slot"])
			cols.append(["SEND DN", FranchisePages.RCOL_DOWN, &"down"])
	return cols


## OVR shown in roster rows: at his lineup slot, else at his best position.
func _row_ovr(team: Team, s: Soldier) -> int:
	var slot := team.slot_of(s) if team != null else &""
	return team.ovr_in_slot(s, slot) if slot != &"" else s.best_ovr()


func _row_role(team: Team, s: Soldier) -> Scheme.Role:
	var slot := team.slot_of(s) if team != null else &""
	return team.scheme.role_for_slot(slot) if slot != &"" else Scheme.best_role(s.stats)


func _ovr_cell(value: int, delta: int, width: int, size := 24) -> Control:
	var r := UiKit.rich("[color=%s]%d[/color]%s" % [UiKit.hex(UiKit.ovr_color(value)), value, pages.delta_bb(delta)], size)
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.custom_minimum_size.x = width
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return r


## One soldier row. `team` is null for free agents (mode "fa"), which open the offer page.
## Hovering or focusing a row shows that soldier in the pane above the table.
func _roster_row(team: Team, s: Soldier, mode: StringName, pane: Control = null) -> Control:
	var cols := _roster_cols(mode)
	var width := 28
	for c in cols:
		width += c[1] + FranchisePages.PCOL_SEP
	var info := Button.new()
	UiKit.style_button(info, UiKit.PANEL, UiKit.ACCENT, 6)
	info.custom_minimum_size = Vector2(width, 44)
	if mode == &"fa":
		info.pressed.connect(func(): pages.open_offer(s))
	else:
		info.pressed.connect(func(): pages.open_player(s))
	if pane != null:
		var preview_fn := func(): _fill_pane(pane, s, team)
		info.mouse_entered.connect(preview_fn)
		info.focus_entered.connect(preview_fn)
	var hb := pages._row(FranchisePages.PCOL_SEP)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 14
	hb.offset_right = -14
	hb.offset_top = 2
	hb.offset_bottom = -2
	info.add_child(hb)
	var name_cell := pages._two_lines(s.display_name(), Color.WHITE, Scheme.ROLE_NAMES[Scheme.best_role(s.stats)], FranchisePages.RCOL_NAME)
	if mode != &"fa" and team != null and team.user_controlled and Progression.can_level_up(s):
		hb.add_child(_name_with_sp(name_cell, s.skill_points))
	else:
		hb.add_child(name_cell)
	hb.add_child(_big_cell(str(s.age), UiKit.TEXT, FranchisePages.RCOL_AGE, 18))
	hb.add_child(_pot_cell(s, FranchisePages.RCOL_POT))
	hb.add_child(_ovr_cell(_row_ovr(team, s), s.morale_ovr_delta(_row_role(team, s)), FranchisePages.RCOL_OVR))
	for g in Stats.GROUP_ORDER:
		hb.add_child(_rating_cell(s.group_rating(g), FranchisePages.RCOL_GROUP_NARROW if mode == &"green" else FranchisePages.RCOL_GROUP))
	if mode == &"fa":
		var yrs := Contracts.preferred_years(s)
		hb.add_child(pages._two_lines(Contracts.money(Contracts.asking(s, yrs)), Color.WHITE, "%d yr%s" % [yrs, "" if yrs == 1 else "s"], FranchisePages.RCOL_CONTRACT, 16))
		var season := pages._season()
		var mine := season.fa.offer_of(season.user_team(), s)
		var n := season.fa.offers_for(s).size()
		hb.add_child(pages._two_lines("%d team%s" % [n, "" if n == 1 else "s"], Color.WHITE if n > 0 else UiKit.MUTED,
			("YOUR OFFER %s" % Contracts.money(mine["salary"])) if not mine.is_empty() else ("unsigned since %d" % s.fa_since if s.fa_since < season.year else ""),
			FranchisePages.RCOL_OFFERS, 15))
		if not mine.is_empty():
			UiKit.style_button(info, UiKit.INFO.darkened(0.7), UiKit.ACCENT, 6)
		return info
	hb.add_child(_big_cell(str(roundi(s.morale)), pages.morale_color(s.morale), FranchisePages.RCOL_MORALE, 18))
	if mode == &"green":
		hb.add_child(pages._two_lines("%d / %d" % [floori(s.reps), int(Soldier.REP_MAX)], Color.WHITE if s.potential_known() else UiKit.INFO,
			"", FranchisePages.RCOL_REPS, 16))  # blue = still scouting, white = potential known (captions stashed in HelpText)
		var st: Array = _green_status(team, s)
		hb.add_child(pages._two_lines("Year %d of %d" % [s.green_seasons + 1, GreenTeam.MAX_SEASONS], Color.WHITE, st[0], FranchisePages.RCOL_STATUS, 15, st[1]))
		return info
	var slot := team.slot_of(s)
	var slot_text := team.scheme.label_for_slot(slot) if slot != &"" else "Bench"
	var status := pages._status_text(s)
	if s.injury_cover_for != 0:
		var inj := GreenTeam.covered(team, s)
		status = "INJ REPL%s" % (" for %s" % inj.short_name() if inj != null else "")
	hb.add_child(pages._two_lines(slot_text, Color.WHITE if slot != &"" else UiKit.MUTED, status, FranchisePages.RCOL_STATUS, 15))
	var tag := GreenTeam.send_down_tag(pages._season(), team, s)
	hb.add_child(_big_cell(tag, UiKit.GOOD if tag == "AVAIL" else (UiKit.BAD if tag == "USED" else UiKit.MUTED), FranchisePages.RCOL_DOWN, 15))
	return info


## Green Team row status: [text, color] - trade request, frustrated, ready to help, or condition.
func _green_status(team: Team, s: Soldier) -> Array:
	if s.trade_request:
		return ["WANTS OUT", UiKit.BAD]
	if s.is_injured():
		return [pages._status_text(s), UiKit.BAD]
	if GreenTeam.is_frustrated(team, s):
		return ["FRUSTRATED", Color("#f97316")]
	if GreenTeam.is_ready(team, s):
		return ["READY", UiKit.GOOD]
	return ["", UiKit.MUTED]  # the neutral "Developing" caption is stashed in HelpText


## The big "selected player" pane over roster-style tables (Madden / 2K roster screen).
func _player_pane() -> PanelContainer:
	var pane := PanelContainer.new()
	var sb := UiKit.flat(UiKit.PANEL, 12, 1, UiKit.LINE)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	pane.add_theme_stylebox_override("panel", sb)
	pane.custom_minimum_size.y = 108
	return pane


func _fill_pane(pane: Control, s: Soldier, team: Team) -> void:
	if not is_instance_valid(pane) or pane.get_meta(&"sid", -1) == s.id:
		return
	pane.set_meta(&"sid", s.id)
	for c in pane.get_children():
		c.queue_free()
	var color := team.color if team != null else UiKit.MUTED
	var h := pages._row(26)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(Portrait.new(s, 92, color, team))
	var mid := pages._vbox(2)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_child(UiKit.label(s.full_name().to_upper(), 15, UiKit.ACCENT))
	mid.add_child(UiKit.label(("\"%s\"" % s.callsign.to_upper()) if s.callsign != "" else s.last_name.to_upper(), 28, Color.WHITE))
	var slot := team.slot_of(s) if team != null else &""
	var where := ("Green Team" if team.green_team.has(s) else ("Starting " + team.scheme.label_for_slot(slot) if slot != &"" else "Bench")) if team != null else "Free agent"
	mid.add_child(UiKit.label("%s   ·   AGE %d   ·   %s" % [Scheme.ROLE_NAMES[Scheme.best_role(s.stats)].to_upper(), s.age, where.to_upper()], 15, UiKit.MUTED))
	var facts := pages._row(34)
	facts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var role := _row_role(team, s)
	var ovr := _row_ovr(team, s)
	facts.add_child(_fact_box("OVR", "[color=%s]%d[/color]%s" % [UiKit.hex(UiKit.ovr_color(ovr)), ovr, pages.delta_bb(s.morale_ovr_delta(role), 16)], false))
	facts.add_child(_fact_box("POT", pages.pot_bb(s), false))
	facts.add_child(pages._fact_box_ctrl("DEV", DevInsignia.make(s.dev, 13.0), false))
	if s.contract != null:
		facts.add_child(_fact_box("SALARY", Contracts.money(s.contract.salary), false))
		facts.add_child(_fact_box("CONTRACT", "EXPIRING" if s.contract.is_expiring() else "%d YR%s" % [s.contract.years, "" if s.contract.years == 1 else "S"], false))
	elif team == null and s.retired_year == 0:
		var yrs := Contracts.preferred_years(s)
		facts.add_child(_fact_box("ASKING", "%s x %d" % [Contracts.money(Contracts.asking(s, yrs)), yrs], false))
	facts.add_child(_fact_box("STATUS", "[color=%s]%s[/color]" % [UiKit.hex(UiKit.BAD if s.is_injured() else UiKit.GOOD),
		("OUT %d WK" % s.injury_weeks) if s.is_injured() else "HEALTHY"], false))
	mid.add_child(facts)
	h.add_child(mid)
	h.add_child(_ring_block("FATIGUE", s.fatigue, 100.0, pages.fatigue_color(s.fatigue), str(roundi(s.fatigue)), Conditioning.status(s.fatigue), 56))
	h.add_child(_ring_block("MORALE", s.morale, 100.0, pages.morale_color(s.morale), str(roundi(s.morale)), Soldier.morale_label(s.morale), 56))
	# The per-group ratings list that used to sit on the right of this header was removed (they are in the table below).
	pane.add_child(h)


func _fact_box(title: String, value_bb: String, boxed := true) -> Control:
	var p: Control = UiKit.panel(UiKit.PANEL_HI, 8) if boxed else MarginContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := pages._vbox(0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(UiKit.label(title, 12, UiKit.MUTED))
	var r := UiKit.rich("[color=white]%s[/color]" % value_bb, 22)
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.custom_minimum_size.x = 90
	box.add_child(r)
	p.add_child(box)
	return p


func _ring_block(title: String, value: float, max_value: float, color: Color, text: String, sub: String, diameter := 84) -> Control:
	var box := pages._vbox(4)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.custom_minimum_size.x = maxi(diameter, 100)
	var t := UiKit.label(title, 12, UiKit.MUTED)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var ring := RingGauge.new(value, max_value, color, text, diameter)
	ring.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(ring)
	var l := UiKit.label(sub, 13, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(l)
	return box


func _contract_cell(s: Soldier, width: int) -> Control:
	var c := s.contract
	if c == null:
		return pages._two_lines("-", UiKit.MUTED, "", width, 16)
	var yrs_text := "EXPIRING" if c.is_expiring() else "%d yr%s left" % [c.years, "" if c.years == 1 else "s"]
	return pages._two_lines(Contracts.money(c.salary), Color.WHITE, yrs_text + (" (G)" if c.green else (" (R)" if c.rookie else "")), width, 16)


## The name cell with a small gold badge holding the soldier's unspent skill points (shown when he can level up).
func _name_with_sp(cell: Control, sp: int) -> Control:
	var h := pages._row(6)
	h.custom_minimum_size.x = FranchisePages.RCOL_NAME
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.custom_minimum_size.x = FranchisePages.RCOL_NAME - 40
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(cell)
	var chip := PanelContainer.new()
	var sb := UiKit.flat(UiKit.GOLD, 9)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	chip.add_theme_stylebox_override("panel", sb)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(UiKit.display(str(sp), 16, Color(0.03, 0.04, 0.08), true))
	h.add_child(chip)
	return h


func _big_cell(text: String, color: Color, width: int, size := 24) -> Control:
	var l := UiKit.label(text, size, color)
	l.custom_minimum_size.x = width
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## A group rating: the number over a thin bar filled to the rating, both in the rating color.
func _rating_cell(value: int, width: int) -> Control:
	var v := pages._vbox(3)
	v.custom_minimum_size.x = width
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(UiKit.label(str(value), 18, UiKit.ovr_color(value)))
	var bar := pages._row(0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var full := width - 16
	var lit := ColorRect.new()
	lit.color = UiKit.ovr_color(value)
	lit.custom_minimum_size = Vector2(maxf(1.0, full * value / 99.0), 5)
	lit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(lit)
	var rest := ColorRect.new()
	rest.color = UiKit.LINE
	rest.custom_minimum_size = Vector2(full - lit.custom_minimum_size.x, 5)
	rest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(rest)
	v.add_child(bar)
	return v


## Table cell: the Potential letter with the dev-star insignia beside it.
func _pot_cell(s: Soldier, width: int, size := 24, star := 9.0) -> Control:
	var hb := pages._row(6)
	hb.custom_minimum_size.x = width
	hb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UiKit.label(s.potential_text(), size if s.potential_known() else mini(size, 18), pages.pot_color(s))
	l.add_theme_font_override("font", UiKit.font_heavy)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(l)
	hb.add_child(DevInsignia.make(s.dev, star))
	return hb


func _potential_legend() -> Control:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	var grades: PackedStringArray = []
	for i in range(Soldier.POTENTIAL_A, -1, -1):
		var floor_txt := ("%d+" % Soldier.POTENTIAL_CUTOFFS[i - 1]) if i > 0 else "<%d" % Soldier.POTENTIAL_CUTOFFS[0]
		grades.append("[color=%s]%s[/color] %s" % [UiKit.hex(pages.potential_color(i)), Soldier.POTENTIAL_LETTERS[i], floor_txt])
	for n in range(Soldier.DEV_MAX, Soldier.DEV_MIN - 1, -1):
		flow.add_child(DevInsignia.make(n, 8.0))
		flow.add_child(UiKit.label("%sx" % str(Progression.AGE_DEV_XP[0][1][n - Soldier.DEV_MIN]), 14, UiKit.TEXT))
	return flow


func _slot_order(team: Team, s: Soldier) -> int:
	var slot := team.slot_of(s)
	var ids := team.scheme.slot_ids()
	if team.green_team.has(s):
		return 200 + team.green_team.find(s)
	return ids.find(slot) if slot != &"" else 100 + team.roster.find(s)


## Short slot label for list rows: the lineup slot, "BN" on the bench, "GT" on the Green Team.
func _slot_tag(team: Team, s: Soldier) -> String:
	if team.green_team.has(s):
		return "GT"
	var slot := team.slot_of(s)
	return String(slot) if slot != &"" else "BN"
