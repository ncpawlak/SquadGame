class_name HubPersonnel
extends RefCounted
## HubPersonnel: functions split out of hub.gd unchanged (see that file). `hub` is the original object.

var hub: FranchiseHub

## The Personnel tab is a custom layout (see _tab_view): the Contracts / Trades / Draft pane,
## live cards, a second row of cards. No tile sections.
func _personnel_sections() -> Array:
	return []


func _personnel_views() -> Array:
	return hub.PERS_VIEWS


func _personnel_view_names() -> Array:
	return hub.PERS_VIEWS


func _draft_live() -> bool:
	return hub.season.draft.is_started() and not hub.draft_done()


## The draft whose recap the Draft tab shows: this year's once it is complete, else the latest past one (null: none yet).
func _recap_draft() -> Draft:
	if hub.season.draft.is_complete():
		return hub.season.draft
	return hub.season.past_drafts[-1] if not hub.season.past_drafts.is_empty() else null


## What a Personnel tab can show: [label, page title (what the page refreshes itself under), builder] per mode.
## One mode means no toggle row. The pages refresh with hub.replace(title, ...), which finds them again by title.
func _personnel_modes(view: int) -> Array:
	match view:
		0:
			return [["Contracts", "Contracts & Payroll", hub.pages.contracts], ["Re-sign", "Re-sign Players", hub.pages.resign]]
		1:
			return [["Offers & Block", "Trades", hub.pages.trade_hub], ["Trade Log", "Trade Log", hub.pages.trade_log]]
		2:
			return [["Free Agency", "Free Agents", hub.pages.free_agents]]
	var out: Array = [["Scouting", "Scouting", hub.pages.scouting], ["Mock Draft", "Mock Draft", hub.pages.mock_draft]]
	if _draft_live():
		out.append(["Draft Room", "Draft Room", hub.pages.draft_room])
	var rd := _recap_draft()
	if rd != null:
		out.append(["Recap", "Draft Recap", func(): return hub.pages.draft_recap(rd)])
	return out


## (view, mode) a refreshing page title belongs to inside a pane tab; (-1, -1) when it is not a pane page.
func _pane_lookup(tab: int, title: String) -> Vector2i:
	if tab == hub.Tab.PERSONNEL and title in ["Trade Offers", "Trade Block"]:
		return Vector2i(1, 0)
	var n: int = hub.PERS_VIEWS.size() if tab == hub.Tab.PERSONNEL else hub.LEAGUE_VIEWS.size()
	for v in n:
		var modes: Array = _personnel_modes(v) if tab == hub.Tab.PERSONNEL else hub._league_modes(v)
		for m in modes.size():
			if modes[m][1] == title:
				return Vector2i(v, m)
	return Vector2i(-1, -1)


## The view that matters most right now (also picks its mode): the draft on draft day, free agency in its window,
## re-signing after the Final, trades in season, contracts otherwise.
func _personnel_default() -> int:
	hub._pers_mode.clear()
	if hub.season.phase == Season.PHASE_OFFSEASON:
		if hub.season.offseason_stage == Season.OFF_DRAFT and _draft_live():
			hub._pers_mode[3] = 2
			return 3
		if hub.season.offseason_stage == Season.OFF_FREE_AGENCY:
			return 2
		if hub.season.offseason_stage == Season.OFF_RESIGN or hub.season.can_resign():
			hub._pers_mode[0] = 1
		return 0
	if hub.season.preseason_camp:
		return 0
	return 1


func _personnel_key_now() -> String:
	return "%d|%s|%s" % [hub.season.year, hub.season.phase, hub.season.offseason_stage]


func _personnel_top() -> Control:
	var key := _personnel_key_now()
	if key != hub._personnel_key:
		hub._personnel_key = key
		hub.personnel_view = _personnel_default()
	hub._pers_box = VBoxContainer.new()
	hub._pers_box.name = "PersonnelPane"
	hub._pers_box.add_theme_constant_override("separation", 4)
	_fill_personnel_box()
	return hub._pers_box


func _pick_personnel_view(i: int) -> void:
	hub.personnel_view = i
	_fill_personnel_box()


## Sub-tab badges: Contracts "!" when over the cap or roster limit, Trades the pending offer count,
## Draft "!" while the user is on the clock.
func _personnel_badges() -> Array:
	var team := hub.season.user_team()
	var cap_issue := Contracts.cap_space(team, hub.season.cap_year()) < 0 or team.is_over_roster_limit()
	var offers := hub.season.trades.offers.size()
	var d := hub.season.draft
	var on_clock := _draft_live() and not d.is_complete() and d.on_the_clock() == team
	return ["!" if cap_issue else "", str(offers) if offers > 0 else "", "", "!" if on_clock else ""]


## One row of text toggles for a tab's sub-views. `pick` gets the mode index.
func _mode_bar(modes: Array, current: int, pick: Callable) -> Control:
	var bar := HBoxContainer.new()
	bar.name = "ModeBar"
	bar.add_theme_constant_override("separation", 4)
	for i in modes.size():
		var idx := i
		var b := Button.new()
		b.text = String(modes[i][0]).to_upper()
		b.custom_minimum_size = Vector2(0, 32)
		b.focus_mode = Control.FOCUS_ALL
		UiKit.style_tab(b, i == current, 16)
		b.pressed.connect(func(): pick.call(idx))
		bar.add_child(b)
	return bar


## `keep`: an in-place refresh (sort, offer, pick) - keep the pane's scroll and focus.
func _fill_personnel_box(keep := false) -> void:
	var scroll_pos := 0
	var focus_index := -1
	if keep:
		var old := hub._pers_box.find_child("PersonnelPaneScroll", true, false) as ScrollContainer
		if old:
			scroll_pos = old.scroll_vertical
		focus_index = hub.app.focusables(hub._pers_box).find(hub.get_viewport().gui_get_focus_owner())
	for c in hub._pers_box.get_children():
		hub._pers_box.remove_child(c)
		c.queue_free()
	hub.personnel_view = clampi(hub.personnel_view, 0, hub.PERS_VIEWS.size() - 1)
	var modes := _personnel_modes(hub.personnel_view)
	var mode := clampi(int(hub._pers_mode.get(hub.personnel_view, 0)), 0, modes.size() - 1)
	hub._pers_mode[hub.personnel_view] = mode
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(hub._subtab_bar(hub.PERS_VIEWS, hub.personnel_view, _personnel_badges(), _pick_personnel_view))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var info := UiKit.rich("[right]%s[/right]" % _personnel_pane_info(), 15)
	info.autowrap_mode = TextServer.AUTOWRAP_OFF
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(info)
	hub._pers_box.add_child(head)
	var frame := _pane_frame()
	hub._pers_box.add_child(frame)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	frame.add_child(inner)
	if modes.size() > 1:
		inner.add_child(_mode_bar(modes, mode, func(i: int):
			hub._pers_mode[hub.personnel_view] = i
			_fill_personnel_box()))
	var sc := ScrollContainer.new()
	sc.name = "PersonnelPaneScroll"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner.add_child(sc)
	hub._scroll = sc
	var body: Control = modes[mode][2].call()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(hub._pad_scroll_body(body))
	if keep:
		hub._restore_pane(sc, scroll_pos, focus_index, hub._pers_box)
	else:
		UiKit.fade_in(body, 0.0, 0.2)
		sc.follow_focus = true


## The framed panel a pane tab's body sits in.
func _pane_frame() -> PanelContainer:
	var frame := PanelContainer.new()
	var sb := UiKit.flat(Color(UiKit.PANEL, 0.85), 4, 1, Color(1, 1, 1, 0.08))
	sb.border_width_top = 3
	sb.border_color = UiKit.ACCENT
	sb.set_content_margin_all(12)
	frame.add_theme_stylebox_override("panel", sb)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return frame


func _personnel_pane_info() -> String:
	var dot := "   [color=#8b97ab]·[/color]   "
	var team := hub.season.user_team()
	var cy := hub.season.cap_year()
	var space := Contracts.cap_space(team, cy)
	return "[color=#8b97ab]PAYROLL[/color] %s [color=#8b97ab]of %s[/color]%s[color=#8b97ab]CAP SPACE[/color] [color=%s]%s[/color]%s[color=#8b97ab]ROSTER[/color] [color=%s]%d / %d[/color]" % [
		Contracts.money(Contracts.payroll(team, cy)), Contracts.money(Contracts.SALARY_CAP), dot,
		UiKit.hex(UiKit.GOOD if space >= 0 else UiKit.BAD), Contracts.money(space), dot,
		UiKit.hex(UiKit.BAD if team.is_over_roster_limit() else Color.WHITE), team.roster.size(), Team.ROSTER_SIZE]
