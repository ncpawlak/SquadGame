class_name TradePages
extends RefCounted
## TradePages: functions split out of franchise_pages.gd unchanged (see that file). `pages` is the original object.

var pages: FranchisePages

func _ai_teams() -> Array:
	var user := pages._season().user_team()
	return pages._season().league.teams.filter(func(t: Team): return t != user)


## Opens the trade builder with `partner` (keeps the current one when null) and optionally
## drops an asset onto either side.
func open_trade(partner: Team = null, get_asset: Dictionary = {}, give_asset: Dictionary = {}) -> void:
	var user := pages._season().user_team()
	if partner == null or partner == user:
		partner = pages._trade_partner if pages._trade_partner != null and pages._trade_partner != user else _ai_teams()[0]
	if partner != pages._trade_partner:
		pages._trade_get = []
	pages._trade_partner = partner
	if not get_asset.is_empty() and not Trades.contains(pages._trade_get, get_asset) and pages._trade_get.size() < Trades.MAX_ASSETS:
		pages._trade_get.append(get_asset)
	if not give_asset.is_empty() and not Trades.contains(pages._trade_give, give_asset) and pages._trade_give.size() < Trades.MAX_ASSETS:
		pages._trade_give.append(give_asset)
	pages._trade_counter = {}
	pages._trade_msg = ""
	pages.hub.open("Trade Center", trade_center)


func _trade_rebuild() -> void:
	pages.hub.replace("Trade Center", trade_center)


func _owns(team: Team, a: Dictionary) -> bool:
	var tr := pages._season().trades
	if Trades.is_pick(a):
		return tr.owner_of(a) == team and not tr.pick_used(pages._season(), a)
	return team.has_player(a["soldier"]) and Trades.tradeable(a["soldier"])


func trade_center() -> Control:
	var s := pages._season()
	var tr := s.trades
	var user := s.user_team()
	if pages._trade_partner == null or pages._trade_partner == user:
		pages._trade_partner = _ai_teams()[0]
	var ai := pages._trade_partner
	pages._trade_give = pages._trade_give.filter(func(a): return _owns(user, a))
	pages._trade_get = pages._trade_get.filter(func(a): return _owns(ai, a))
	var v := pages._vbox(6)
	var top := pages._row(10)
	top.add_child(UiKit.label("PARTNER", 15, UiKit.MUTED))
	top.add_child(UiKit.button("  <  ", func(): _cycle_partner(-1), 18))
	top.add_child(_partner_box(ai))
	top.add_child(UiKit.button("  >  ", func(): _cycle_partner(1), 18))
	var m := tr.mode(s, ai)
	var mcol: String = {Trades.CONTENDER: "#22c55e", Trades.BALANCED: "#e5e7eb", Trades.REBUILDING: "#38bdf8"}[m]
	var info := UiKit.rich("[color=%s]%s[/color]   -   OVR [color=white]%d[/color]   -   %s   -   cap space [color=white]%s[/color]" % [
		mcol, Trades.MODE_NAMES[m].to_upper(), ai.team_ovr(), s.record_text(ai), Contracts.money(Contracts.cap_space(ai, s.cap_year()))], 16)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(info)
	var pips := ""
	for i in Trades.PATIENCE:
		pips += "[color=%s]●[/color]" % ("#f59e0b" if i < tr.patience_of(ai) else "#334155")
	var pat := UiKit.rich("PATIENCE  [font_size=22]%s[/font_size]" % pips, 15)
	pat.custom_minimum_size.x = 190
	pat.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(pat)
	v.add_child(top)
	var open := tr.window_open(s)
	var win := UiKit.rich("TRADE WINDOW  [color=%s]%s[/color]   -   max %d assets a side" % [
		"#22c55e" if open else "#ef4444", tr.window_text(s), Trades.MAX_ASSETS], 15)
	win.tooltip_text = "A team ending over the cap takes back at most %d%% of the salary it sends out; nobody may cross the apron." % roundi(Trades.SALARY_MATCH * 100.0)
	win.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(win)
	var sides := pages._row(16)
	sides.add_child(_trade_side("YOU GIVE", user, pages._trade_give))
	sides.add_child(_trade_side("YOU GET", ai, pages._trade_get))
	v.add_child(sides)
	var both_empty := pages._trade_give.is_empty() and pages._trade_get.is_empty()
	var it := tr.interest(s, ai, pages._trade_give, pages._trade_get) if not pages._trade_get.is_empty() else 0.0
	var irow := pages._row(14)
	irow.add_child(UiKit.label("INTEREST", 15, UiKit.MUTED))
	irow.add_child(_interest_bar(it))
	var q := UiKit.rich("[i]\"%s\"[/i]   [color=#8b97ab]- %s front office[/color]" % [UiKit.esc(tr.quote(s, ai, pages._trade_give, pages._trade_get)), UiKit.esc(ai.name)], 17)
	q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	q.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	irow.add_child(q)
	v.add_child(irow)
	if not pages._trade_give.is_empty() and not pages._trade_get.is_empty():
		v.add_child(UiKit.rich("[color=#8b97ab]MARKET VALUE FOR YOU[/color]   %s" % _fairness_text(tr.fair_ratio(s, pages._trade_get, pages._trade_give)), 15))
		v.add_child(UiKit.rich("[color=#8b97ab]YOUR LINEUP[/color]   %s" % _lineup_text(tr.lineup_change(user, pages._trade_give, pages._trade_get), tr.useful_ratio(s, user, pages._trade_get, pages._trade_give)), 15))
		if tr.sidegrade(user, pages._trade_give, pages._trade_get):
			v.add_child(UiKit.label("Heads up: an incoming player would bench a starter without a clearly better outlook over the next 3 seasons (older or lower potential).", 15, UiKit.BAD))
	var err := "" if both_empty else tr.validate(s, user, pages._trade_give, ai, pages._trade_get)
	v.add_child(UiKit.rich(_trade_after_text(user, pages._trade_give, pages._trade_get) + "\n" + _trade_after_text(ai, pages._trade_get, pages._trade_give), 15))
	if err != "":
		v.add_child(UiKit.label(err, 15, UiKit.BAD))
	var actions := pages._row(10)
	var propose := UiKit.action_button("Propose Trade", func():
		var r := tr.propose(s, ai, pages._trade_give, pages._trade_get)
		pages._trade_counter = {}
		match r["result"]:
			"accepted":
				pages.hub.app.toast(r["text"])
				pages._trade_msg = "Trade complete. Welcome to the new guys."
				pages._trade_msg_color = UiKit.GOOD
				pages._trade_give = []
				pages._trade_get = []
			"counter":
				pages._trade_counter = r
				pages._trade_msg = r["text"]
				pages._trade_msg_color = UiKit.ACCENT
			_:
				pages._trade_msg = r["text"]
				pages._trade_msg_color = UiKit.BAD
		_trade_rebuild(), 18)
	propose.disabled = err != "" or pages._trade_get.is_empty() or not open
	UiKit.dock_footer(v, UiKit.nav_footer(propose))   # forward action: pinned bottom-right
	var wwit := UiKit.button("What would it take?", func():
		var g := tr.what_would_it_take(s, ai, pages._trade_give, pages._trade_get)
		pages._trade_counter = {}
		if g.is_empty():
			pages._trade_msg = "%s: \"Nothing you could add gets this done.\"" % ai.abbrev
			pages._trade_msg_color = UiKit.BAD
		else:
			pages._trade_give = g
			pages._trade_msg = "%s would do it for this package." % ai.abbrev
			pages._trade_msg_color = UiKit.INFO
		_trade_rebuild(), 16)
	wwit.disabled = pages._trade_get.is_empty() or not open
	actions.add_child(wwit)
	actions.add_child(UiKit.button("Clear", func():
		pages._trade_give = []
		pages._trade_get = []
		pages._trade_counter = {}
		pages._trade_msg = ""
		_trade_rebuild(), 16))
	actions.add_child(UiKit.button("Offers (%d)" % tr.offers.size(), func(): pages.hub.open("Trade Offers", trade_offers), 16))
	actions.add_child(UiKit.button("Trade Block", func(): pages.hub.open("Trade Block", trade_block), 16))
	actions.add_child(UiKit.button("Trade Log", func(): pages.hub.open("Trade Log", trade_log), 16))
	v.add_child(actions)
	if pages._trade_msg != "":
		v.add_child(UiKit.label(pages._trade_msg, 17, pages._trade_msg_color))
	if not pages._trade_counter.is_empty():
		v.add_child(_counter_panel(ai))
	var lists := pages._row(16)
	lists.add_child(_asset_list("YOUR ROSTER & PICKS", user, true))
	lists.add_child(_asset_list("%s ROSTER & PICKS" % ai.name.to_upper(), ai, false))
	var lsc := ScrollContainer.new()
	lsc.custom_minimum_size = Vector2(0, 300)
	lsc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lists.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lsc.add_child(lists)
	v.add_child(lsc)
	return v


func _cycle_partner(dir: int) -> void:
	var teams := _ai_teams()
	var i := teams.find(pages._trade_partner)
	pages._trade_partner = teams[(i + dir + teams.size()) % teams.size()]
	pages._trade_get = []
	pages._trade_counter = {}
	pages._trade_msg = ""
	_trade_rebuild()


func _trade_after_text(t: Team, out_assets: Array, in_assets: Array) -> String:
	var s := pages._season()
	var players_in := in_assets.filter(func(a): return not Trades.is_pick(a))
	var players_out := out_assets.filter(func(a): return not Trades.is_pick(a))
	var sal := 0
	for a in players_in:
		sal += a["soldier"].contract.salary
	for a in players_out:
		sal -= a["soldier"].contract.salary
	var space := Contracts.cap_space(t, s.cap_year()) - sal
	var up := func(a): return not s.league.team_of(a["soldier"]).green_team.has(a["soldier"])
	var roster := t.roster_count() + players_in.filter(up).size() - players_out.filter(up).size()
	var note := ""
	if roster > Team.ROSTER_SIZE:
		note = "  [color=#ef4444](%s)[/color]" % ("must cut %d before the next match" % (roster - Team.ROSTER_SIZE) if t.user_controlled else "will shop or cut %d" % (roster - Team.ROSTER_SIZE))
	var m := Trades.salary_match(s, t, out_assets, in_assets)
	var match_text := ""
	if not out_assets.is_empty() or not in_assets.is_empty():
		match_text = "  -  salary out [color=white]%s[/color] / in [color=%s]%s[/color]" % [Contracts.money(m["out"]), "white" if m["ok"] else "#ef4444", Contracts.money(m["in"])]
		if m["max_in"] >= 0:
			match_text += " [color=%s](max %s)[/color]" % ["#8b97ab" if m["ok"] else "#ef4444", Contracts.money(m["max_in"])]
	return "[color=#8b97ab]%s AFTER[/color]  cap space [color=%s]%s[/color]%s  -  roster [color=%s]%d[/color]/%d%s" % [
		t.abbrev, "#22c55e" if space >= 0 else ("#f59e0b" if Contracts.SALARY_CAP - space <= Contracts.TAX_LINE else "#ef4444"), Contracts.money(space), match_text, "#ef4444" if roster > Team.ROSTER_SIZE else "white", roster, Team.ROSTER_SIZE, note]


## Fixed-width partner name (logo + full name) so paging teams never moves the arrows;
## long names step the font down to fit.
func _partner_box(t: Team) -> Control:
	const W := 340
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size = Vector2(W, 44)
	box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.clip_contents = true
	box.add_child(UiKit.team_logo(t, 40))
	var font := ThemeDB.fallback_font
	var fs := 20
	while fs > 13 and font.get_string_size(t.name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > W - 52:
		fs -= 1
	var l := UiKit.label(t.name, fs, Color.WHITE)
	l.custom_minimum_size.x = W - 48
	l.clip_text = true
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_FILL
	box.add_child(l)
	return box


func _interest_bar(it: float) -> Control:
	const BAR_MAX := 1.25
	const BAR_W := 360.0
	var bar := ProgressBar.new()
	bar.max_value = BAR_MAX
	bar.step = 0.0
	bar.value = clampf(it, 0.0, BAR_MAX)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(BAR_W, 18)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("background", UiKit.flat(UiKit.LINE, 4))
	var col := UiKit.GOOD if it >= 1.0 else (UiKit.ACCENT if it >= Trades.COUNTER_FLOOR else UiKit.BAD)
	var fill := UiKit.flat(col, 4)
	fill.content_margin_top = 0
	fill.content_margin_bottom = 0
	bar.add_theme_stylebox_override("fill", fill)
	var tick := ColorRect.new()
	tick.color = Color(1, 1, 1, 0.85)
	tick.position = Vector2(BAR_W / BAR_MAX - 1.0, -3)
	tick.size = Vector2(2, 24)
	tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(tick)
	return bar


## One side of the deal: the chosen assets (click to remove).
func _trade_side(title: String, team: Team, list: Array) -> Control:
	var p := UiKit.panel(UiKit.PANEL, 10)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size.y = 96
	var v := pages._vbox(4)
	p.add_child(v)
	var head := pages._row(8)
	head.add_child(UiKit.label("%s  (%d/%d)" % [title, list.size(), Trades.MAX_ASSETS], 16, UiKit.ACCENT))
	head.add_child(UiKit.team_chip(team, 13))
	v.add_child(head)
	for a in list:
		var asset: Dictionary = a
		var row := pages._row(10)
		if not Trades.is_pick(asset):
			row.add_child(Portrait.new(asset["soldier"], 34, team.color, team))
		var txt := _asset_line(asset)
		var b := UiKit.button("✕  " + txt, func():
			pages._trade_give = Trades.without(pages._trade_give, asset)
			pages._trade_get = Trades.without(pages._trade_get, asset)
			pages._trade_counter = {}
			_trade_rebuild(), 15)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
		v.add_child(row)
	return p


func _asset_line(a: Dictionary) -> String:
	var s := pages._season()
	if Trades.is_pick(a):
		return s.trades.pick_text(s, a)
	var so: Soldier = a["soldier"]
	return "%s  -  %s  -  %d OVR  -  age %d  -  %s x %d" % [so.display_name(), Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.best_ovr(), so.age,
		Contracts.money(so.contract.salary), so.contract.years]


## A team's roster and picks; clicking toggles an asset on that side of the deal.
func _asset_list(title: String, team: Team, mine: bool) -> Control:
	var s := pages._season()
	var tr := s.trades
	var v := pages._vbox(4)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(pages._section(title))
	var hdr := pages._row(FranchisePages.PCOL_SEP)
	for c in [["", 24], ["SOLDIER", 200], ["POS", 70], ["AGE", 40], ["POT", 58], ["OVR", 46], ["CONTRACT", 110], ["ROLE", 90]]:
		var l := UiKit.label(c[0], 13, UiKit.MUTED)
		l.custom_minimum_size.x = c[1]
		hdr.add_child(l)
	v.add_child(hdr)
	var chosen := pages._trade_give if mine else pages._trade_get
	var roster: Array = team.org()
	roster.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr())
	for so: Soldier in roster:
		var asset := Trades.player_asset(so)
		var ok := Trades.tradeable(so)
		var picked := Trades.contains(chosen, asset)
		var hb := pages._row(FranchisePages.PCOL_SEP)
		var star := UiKit.label("★" if tr.on_block(s, team, so) else "", 16, UiKit.ACCENT)
		star.custom_minimum_size.x = 24
		hb.add_child(star)
		hb.add_child(pages._two_lines(so.display_name(), Color.WHITE if ok else UiKit.MUTED, "TRADE REQUESTED" if so.trade_request else (
			"LOCKED %d WK" % so.contract.trade_lock if so.contract != null and so.contract.trade_lock > 0 else ""), 200, 15))
		hb.add_child(pages._big_cell(Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], UiKit.TEXT, 70, 14))
		hb.add_child(pages._big_cell(str(so.age), UiKit.TEXT, 40, 15))
		hb.add_child(pages._pot_cell(so, 58, 18, 8.0))
		hb.add_child(pages._big_cell(str(so.best_ovr()), UiKit.ovr_color(so.best_ovr()), 46, 20))
		hb.add_child(pages._two_lines(Contracts.money(so.contract.salary) if so.contract != null else "-", Color.WHITE,
			("%d yr%s" % [so.contract.years, "" if so.contract.years == 1 else "s"]) if ok else "EXPIRING", 110, 15))
		var slot := team.slot_of(so)
		var slot_text := "Green Team" if team.green_team.has(so) else (team.scheme.label_for_slot(slot) if slot != &"" else "Bench")
		hb.add_child(pages._two_lines(slot_text, Color.WHITE if slot != &"" else UiKit.MUTED, pages._status_text(so), 90, 14))
		var row := pages._row(6)
		var btn := pages._click_wrap(hb, func(): _toggle_asset(asset, mine), 46)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.disabled = not ok
		if picked:
			btn.add_theme_stylebox_override("normal", UiKit.flat(UiKit.ACCENT.darkened(0.65), 6, 2, UiKit.ACCENT))
		row.add_child(btn)
		row.add_child(UiKit.button("Card", func(): pages.open_player(so), 13))
		v.add_child(row)
	var picks := tr.picks_of(s, team)
	if not picks.is_empty():
		v.add_child(pages._section("DRAFT PICKS"))
	for a in picks:
		var asset: Dictionary = a
		var picked := Trades.contains(chosen, asset)
		var hb := pages._row(FranchisePages.PCOL_SEP)
		var sp := Control.new()
		sp.custom_minimum_size.x = 24
		hb.add_child(sp)
		var via := "" if asset["orig"] == team else "   via %s" % asset["orig"].abbrev
		hb.add_child(pages._two_lines(tr.pick_text(s, asset, false) + via, Color.WHITE, tr.pick_text(s, asset).get_slice("  -  ", 1), 420, 15))
		var btn := pages._click_wrap(hb, func(): _toggle_asset(asset, mine), 42)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if picked:
			btn.add_theme_stylebox_override("normal", UiKit.flat(UiKit.ACCENT.darkened(0.65), 6, 2, UiKit.ACCENT))
		v.add_child(btn)
	return v


func _toggle_asset(a: Dictionary, mine: bool) -> void:
	var list := pages._trade_give if mine else pages._trade_get
	if Trades.contains(list, a):
		list = Trades.without(list, a)
	elif list.size() >= Trades.MAX_ASSETS:
		pages.hub.app.toast("At most %d assets per side." % Trades.MAX_ASSETS)
		return
	else:
		list = list + [a]
	if mine:
		pages._trade_give = list
	else:
		pages._trade_get = list
	pages._trade_counter = {}
	pages._trade_msg = ""
	_trade_rebuild()


func _counter_panel(ai: Team) -> Control:
	var s := pages._season()
	var c := pages._trade_counter
	var p := UiKit.panel(UiKit.PANEL_HI, 10)
	var v := pages._vbox(8)
	p.add_child(v)
	v.add_child(UiKit.label("COUNTER-OFFER FROM %s" % ai.name.to_upper(), 17, UiKit.ACCENT))
	v.add_child(UiKit.rich("[color=#8b97ab]YOU GIVE[/color]  %s" % UiKit.esc(", ".join(PackedStringArray(c["give"].map(func(a): return Trades.asset_text(s, a))))), 16))
	v.add_child(UiKit.rich("[color=#8b97ab]YOU GET[/color]   %s" % UiKit.esc(", ".join(PackedStringArray(c["get"].map(func(a): return Trades.asset_text(s, a))))), 16))
	var h := pages._row(10)
	h.add_child(UiKit.action_button("Accept Counter", func():
		var err := s.trades.validate(s, s.user_team(), c["give"], ai, c["get"])
		if err != "":
			pages.hub.app.toast(err)
			return
		s.trades.execute(s, s.user_team(), c["give"], ai, c["get"])
		pages.hub.app.toast("Trade complete with %s." % ai.name)
		pages.hub.app.stamp("Trade complete", ai.name)
		pages._trade_give = []
		pages._trade_get = []
		pages._trade_counter = {}
		pages._trade_msg = "Trade complete. Welcome to the new guys."
		pages._trade_msg_color = UiKit.GOOD
		_trade_rebuild(), 16))
	h.add_child(UiKit.button("Load into builder", func():
		pages._trade_give = c["give"]
		pages._trade_get = c["get"]
		pages._trade_counter = {}
		_trade_rebuild(), 15))
	h.add_child(UiKit.button("Decline", func():
		pages._trade_counter = {}
		pages._trade_msg = ""
		_trade_rebuild(), 15))
	v.add_child(h)
	return p


## The Personnel pane's Trades view: a card into the manual Trade Center builder, incoming offers,
## then the trade block (your blocked players + links to the league block and your block editor).
## Offer/block actions refresh it via hub.replace("Trade Offers"/"Trade Block").
func trade_hub() -> Control:
	var s := pages._season()
	var tr := s.trades
	var v := pages._vbox(14)
	v.add_child(UiKit.rich("[color=#8b97ab]TRADE WINDOW[/color]   [color=%s]%s[/color]" % [
		"#22c55e" if tr.window_open(s) else "#ef4444", tr.window_text(s)], 17))
	var card: Button = pages.hub._stat_card("Trade Center", str(s.league.teams.size() - 1), "TRADE PARTNERS",
		"", Color("#f97316"),
		func(): pages.hub.open("Trade Center", trade_center), "OPEN" if tr.window_open(s) else "")
	card.name = "TradeCenterCard"
	v.add_child(card)
	v.add_child(pages._section("Trade offers  (%d)" % tr.offers.size()))
	v.add_child(trade_offers())
	v.add_child(pages._section("Trade block"))
	v.add_child(_my_block_summary())
	return v


## Two buttons into the block pages, then a compact list of your players on the block.
func _my_block_summary() -> Control:
	var s := pages._season()
	var tr := s.trades
	var user := s.user_team()
	var v := pages._vbox(8)
	var h := pages._row(10)
	var league_btn := UiKit.button("League trade block  (%d)" % _league_block().size(), func(): pages.hub.open("League Trade Block", league_block), 16)
	league_btn.name = "LeagueBlockButton"
	h.add_child(league_btn)
	var add_btn := UiKit.button("Add players to your block", func(): pages.hub.open("Trade Block", trade_block), 16)
	add_btn.name = "EditBlockButton"
	h.add_child(add_btn)
	v.add_child(h)
	var mine: Array = user.roster.filter(func(x: Soldier): return tr.block.has(x.id))
	for so: Soldier in mine:
		var p := so
		var row := pages._row(10)
		row.name = "MyBlockRow"
		var info := UiKit.button("★ %s   ·   %s  ·  age %d  ·  OVR %d" % [so.display_name(),
			Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.age, so.best_ovr()], func(): pages.open_player(p), 16)
		info.alignment = HORIZONTAL_ALIGNMENT_LEFT
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		row.add_child(UiKit.button("Shop him", func(): open_trade(null, {}, Trades.player_asset(p)), 15))
		row.add_child(UiKit.button("Remove", func():
			tr.block.erase(p.id)
			pages.hub.replace("Trade Block", trade_block), 15))
		v.add_child(row)
	return v


## AI players currently on the block league-wide: [[team, soldier], ...] best first.
func _league_block() -> Array:
	var s := pages._season()
	var out: Array = []
	for t: Team in s.league.teams:
		if t.user_controlled:
			continue
		for so: Soldier in t.roster:
			if s.trades.on_block(s, t, so):
				out.append([t, so])
	out.sort_custom(func(a, b): return a[1].best_ovr() > b[1].best_ovr())
	return out


## Players other teams are shopping. Click for the card; "Shop him" opens the Trade Center with him asked for.
func league_block() -> Control:
	var v := pages._vbox(8)
	var list := _league_block()
	if list.is_empty():
		v.add_child(FrontEnd.empty_note("No other team is shopping anyone right now."))
	for e in list:
		var t: Team = e[0]
		var p: Soldier = e[1]
		var row := pages._row(10)
		row.name = "LeagueBlockRow"
		var info := Button.new()
		UiKit.style_button(info, UiKit.PANEL, UiKit.ACCENT, 4)
		info.custom_minimum_size.y = 64
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.pressed.connect(func(): pages.open_player(p))
		var hb := pages._row(14)
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.set_anchors_preset(Control.PRESET_FULL_RECT)
		hb.offset_left = 14
		hb.offset_right = -14
		info.add_child(hb)
		var por := Portrait.new(p, 48, t.color, t)
		por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(por)
		var sub := "%s  ·  age %d" % [Scheme.ROLE_NAMES[Scheme.best_role(p.stats)], p.age]
		if p.trade_request:
			sub += "  ·  [TRADE REQUESTED]"
		hb.add_child(pages._two_lines(p.display_name(), Color.WHITE, sub, 300, 17))
		var chip := UiKit.team_chip(t, 15)
		chip.custom_minimum_size.x = 240
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(chip)
		var ol := pages._big_cell(str(p.best_ovr()), UiKit.ovr_color(p.best_ovr()), 64, 30)
		ol.add_theme_font_override("font", UiKit.font_heavy)
		hb.add_child(ol)
		hb.add_child(pages._pot_cell(p, 64, 26))
		hb.add_child(_contract_pips(p, 150))
		row.add_child(info)
		var shop := UiKit.button("Shop him", func(): open_trade(t, Trades.player_asset(p)), 15)
		shop.custom_minimum_size = Vector2(120, 64)
		shop.disabled = not Trades.tradeable(p)
		row.add_child(shop)
		v.add_child(row)
	return v


## "Fair (0.97x market value)" coloured by how even a deal is for the user (r = value they get / give).
func _fairness_text(r: float) -> String:
	var col := "#22c55e" if r >= Trades.FAIR_LOW and r <= Trades.FAIR_HIGH else ("#f59e0b" if r >= Trades.FAIR_LOW * 0.75 and r <= Trades.FAIR_HIGH * 1.2 else "#ef4444")
	return "[color=%s]%s[/color]  [color=#8b97ab](you get %.2fx the market value you give)[/color]" % [col, Trades.fairness_label(r), r]


## "Your lineup: weaker (-1.1 avg)" plus how much of the incoming value would actually play.
## `delta` is the change in the user's average lineup rating, `useful` usable value / market value given.
func _lineup_text(delta: float, useful: float) -> String:
	var word := "unchanged"
	var col := "#8b97ab"
	if delta <= -0.05:
		word = "weaker (%.1f avg rating)" % delta
		col = "#ef4444" if delta <= -0.4 else "#f59e0b"
	elif delta >= 0.05:
		word = "stronger (+%.1f avg rating)" % delta
		col = "#22c55e"
	var use_col := "#22c55e" if useful >= Trades.FAIR_LOW else ("#f59e0b" if useful >= Trades.FAIR_LOW * 0.75 else "#ef4444")
	return "[color=%s]%s[/color]  [color=#8b97ab](usable value [/color][color=%s]%.2fx[/color][color=#8b97ab] of what you give)[/color]" % [col, word, use_col, useful]


func trade_offers() -> Control:
	var s := pages._season()
	var tr := s.trades
	var v := pages._vbox(12)
	if tr.offers.is_empty():
		v.add_child(FrontEnd.empty_note("No offers right now. Put players on the trade block to draw interest."))
	for o in tr.offers.duplicate():
		var offer: Dictionary = o
		var team: Team = offer["team"]
		var p := UiKit.panel(UiKit.PANEL, 10)
		var ph := pages._row(16)
		p.add_child(ph)
		var pv := pages._vbox(8)
		pv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ph.add_child(pv)
		pv.add_child(UiKit.team_chip(team, 16))
		pv.add_child(UiKit.rich("[color=#8b97ab]THEY OFFER[/color]   [color=white]%s[/color]" % UiKit.esc(", ".join(PackedStringArray(offer["give"].map(func(a): return Trades.asset_text(s, a))))), 17))
		pv.add_child(UiKit.rich("[color=#8b97ab]FOR YOUR[/color]     [color=white]%s[/color]" % UiKit.esc(", ".join(PackedStringArray(offer["get"].map(func(a): return Trades.asset_text(s, a))))), 17))
		if String(offer.get("reason", "")) != "":
			pv.add_child(UiKit.rich("[color=#8b97ab]WHY[/color]  [i]%s[/i]" % UiKit.esc(String(offer["reason"])), 15))
		pv.add_child(UiKit.rich("[color=#8b97ab]VALUE[/color]  %s" % _fairness_text(tr.fair_ratio(s, offer["give"], offer["get"])), 15))
		var me := s.user_team()
		pv.add_child(UiKit.rich("[color=#8b97ab]LINEUP[/color]  %s" % _lineup_text(tr.lineup_change(me, offer["get"], offer["give"]), tr.useful_ratio(s, me, offer["give"], offer["get"])), 15))
		var h := pages._row(10)
		h.add_child(UiKit.action_button("Accept", func():
			var err := tr.accept_offer(s, offer)
			pages.hub.app.toast(err if err != "" else "Trade complete with %s." % team.name)
			if err == "":
				pages.hub.app.stamp("Trade complete", team.name)
			pages.hub.replace("Trade Offers", trade_offers), 16))
		h.add_child(UiKit.button("Counter in builder", func():
			pages._trade_partner = team
			pages._trade_give = offer["get"].duplicate()
			pages._trade_get = offer["give"].duplicate()
			pages._trade_counter = {}
			pages._trade_msg = ""
			pages.hub.open("Trade Center", trade_center), 15))
		h.add_child(UiKit.button("Decline", func():
			tr.offers.erase(offer)
			pages.hub.replace("Trade Offers", trade_offers), 15))
		h.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ph.add_child(h)
		v.add_child(p)
	return v


func trade_block() -> Control:
	var s := pages._season()
	var tr := s.trades
	var user := s.user_team()
	var v := pages._vbox(8)
	var roster: Array = user.org()
	roster.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr())
	var head := pages._row(8)
	var spacer := Control.new()
	spacer.custom_minimum_size.x = 14 + 48 + 8 + 230
	head.add_child(spacer)
	for c in [["OVR", 64], ["POT", 64]]:
		head.add_child(_col_head(c[0], c[1]))
	for g in Stats.GROUP_ORDER:
		head.add_child(_col_head(Stats.GROUP_LABELS[g].to_upper(), 92))
	head.add_child(_col_head("CONTRACT", 150))
	head.add_child(_col_head("MORALE", 70))
	v.add_child(head)
	for so: Soldier in roster:
		var p := so
		var on := tr.block.has(so.id)
		var row := pages._row(10)
		var info := Button.new()
		UiKit.style_button(info, UiKit.ACCENT.darkened(0.6) if on else UiKit.PANEL, UiKit.ACCENT, 4)
		info.custom_minimum_size.y = 64
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.pressed.connect(func(): pages.open_player(p))
		var hb := pages._row(8)
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.set_anchors_preset(Control.PRESET_FULL_RECT)
		hb.offset_left = 14
		hb.offset_right = -14
		info.add_child(hb)
		info.custom_minimum_size.x = 14 + 48 + 8 + 230 + 8 + 64 + 8 + 64 + 8 + 92 * Stats.GROUP_ORDER.size() + 8 * Stats.GROUP_ORDER.size() + 150 + 8 + 70 + 14
		var por := Portrait.new(so, 48, user.color, user)
		por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(por)
		var sub := "%s  ·  age %d" % [Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.age]
		if so.trade_request:
			sub += "  ·  [TRADE REQUESTED]"
		var nm := pages._two_lines(("★ " if on else "") + so.display_name(), Color.WHITE, sub, 230, 17)
		if so.trade_request:
			nm.get_child(1).add_theme_color_override("font_color", UiKit.ACCENT.lightened(0.2))
		hb.add_child(nm)
		var ovr := so.best_ovr()
		var ol := pages._big_cell(str(ovr), UiKit.ovr_color(ovr), 64, 30)
		ol.add_theme_font_override("font", UiKit.font_heavy)
		hb.add_child(ol)
		hb.add_child(pages._pot_cell(so, 64, 26))
		for g in Stats.GROUP_ORDER:
			hb.add_child(pages._rating_cell(so.group_rating(g), 92))
		hb.add_child(_contract_pips(so, 150))
		hb.add_child(pages._big_cell("%d" % roundi(so.morale), UiKit.ovr_color(roundi(so.morale)), 70, 20))
		row.add_child(info)
		var toggle := func():
			if tr.block.has(p.id):
				tr.block.erase(p.id)
			else:
				tr.block[p.id] = true
			pages.hub.replace("Trade Block", trade_block)
		var b := UiKit.action_button("★ On the block", toggle, 15) if on else UiKit.button("Add to block", toggle, 15)
		b.custom_minimum_size = Vector2(140, 64)
		b.disabled = not Trades.tradeable(so)
		if not Trades.tradeable(so):
			b.text = "Expiring"
		row.add_child(b)
		var shop := UiKit.button("Shop him", func(): open_trade(null, {}, Trades.player_asset(p)), 15)
		shop.custom_minimum_size = Vector2(120, 64)
		row.add_child(shop)
		v.add_child(row)
	return v


func _col_head(text: String, width: int) -> Label:
	var l := UiKit.label(text, 12, UiKit.MUTED)
	l.custom_minimum_size.x = width
	l.clip_text = true
	return l


## Salary over one pip per year left (lit in the trim colour; amber when expiring).
func _contract_pips(s: Soldier, width: int) -> Control:
	var v := pages._vbox(5)
	v.custom_minimum_size.x = width
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var c := s.contract
	if c == null:
		v.add_child(UiKit.label("-", 16, UiKit.MUTED))
		return v
	v.add_child(UiKit.label(Contracts.money(c.salary), 17, Color.WHITE))
	var pips := pages._row(4)
	pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lit_c := UiKit.GOLD if c.is_expiring() else UiKit.TRIM
	for i in 5:
		var r := ColorRect.new()
		r.color = lit_c if i < c.years else UiKit.LINE
		r.custom_minimum_size = Vector2(18, 5)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips.add_child(r)
	var yl := UiKit.label("EXP" if c.is_expiring() else "%dY" % c.years, 11, lit_c)
	pips.add_child(yl)
	v.add_child(pips)
	return v


func trade_log() -> Control:
	var s := pages._season()
	var v := pages._vbox(10)
	var hist: Array = s.trades.history
	if hist.is_empty():
		v.add_child(FrontEnd.empty_note("No trades yet."))
	for i in range(hist.size() - 1, -1, -1):
		var p := UiKit.panel(UiKit.PANEL, 8)
		p.add_child(UiKit.rich(pages.trade_headline(hist[i]), 16))
		v.add_child(p)
	var cuts: Array = s.trades.moves.filter(func(m): return m["kind"] == &"cut")
	if not cuts.is_empty():
		v.add_child(pages._section("ROSTER CUTS"))
		for i in range(cuts.size() - 1, -1, -1):
			var m: Dictionary = cuts[i]
			var so: Soldier = m["soldier"]
			v.add_child(UiKit.rich("[color=#ef4444]CUT[/color]  [color=#8b97ab]%d %s[/color]   [color=white]%s[/color] released %s (%d OVR, age %d)%s." % [
				m["year"], m["when"], UiKit.esc(m["team"].name), UiKit.esc(so.display_name()), so.best_ovr(), so.age,
				" - " + UiKit.esc(m["reason"]) if m.has("reason") else ""], 15))
	return v
