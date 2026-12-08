class_name HubFeed
extends RefCounted
## HubFeed: functions split out of hub.gd unchanged (see that file). `hub` is the original object.

var hub: FranchiseHub

## News feed: one row per story. cat: &"league" (Player of the Week, upsets, wire, signings, trades,
## injuries, retirements, player stories) or &"prospect" (draft class).
func _feed_items() -> Array:
	var out: Array = []
	var add := func(cat: StringName, tag: String, body: String, accent: Color, cb: Callable):
		out.append({"cat": cat, "tag": tag, "body": body, "accent": accent, "cb": cb})
	# After each offseason step, a card that opens its recap.
	if hub.season.phase == Season.PHASE_OFFSEASON or hub.season.preseason_camp:
		var steps := hub.season.news.digest_steps(hub.season)
		if not steps.is_empty():
			var step: String = steps[-1]
			add.call(&"league", "OFFSEASON RECAP  ·  %s" % step.to_upper(), "[color=white]What happened in %s[/color]\n[font_size=13]%s[/font_size]" % [
				UiKit.esc(step), UiKit.esc(hub.season.news.digest_summary(hub.season, step))], Color("#f59e0b"), hub.open_offseason_recap)
	# Around the league.
	var week := hub._last_week_with_results()
	var potw := SeasonReview.player_of_week(hub.season, week)
	if not potw.is_empty():
		var ps: Soldier = potw["soldier"]
		var pl: Dictionary = potw["line"]
		var n_potw := SeasonReview.potw_count(hub.season, ps, week)
		var body := UiKit.logo_bb(potw["team"], 26) + "[color=white]%s[/color] (%s)  ·  %s   %d K  %d A  %d SV  %d dmg" % [
			UiKit.esc(ps.tag()), potw["team"].abbrev, hub.season.week_label(week), pl["kills"], pl["assists"], pl.get("saves", 0), pl["damage"]]
		if n_potw > 1:
			body += "\n[font_size=13]His %s Player of the Week this season[/font_size]" % UiKit.ordinal(n_potw)
		add.call(&"league", "PLAYER OF THE WEEK", body, UiKit.ACCENT, func(): hub.pages.open_player(ps))
	if hub.season.review != null and not hub.season.review.awards.is_empty():
		var a: Dictionary = hub.season.review.awards[0]
		add.call(&"league", "%d MVP" % hub.season.review.year, UiKit.logo_bb(a["team"], 26) + "[color=white]%s[/color] (%s)" % [
			UiKit.esc(a["soldier"].display_name()), a["team"].abbrev], UiKit.ACCENT, func(): hub.open("Season Awards", hub.pages.awards))
	for u in Newsroom.upsets_in(hub.season, week):
		var m: ScheduledMatch = u["m"]
		var w: Team = u["w"]
		var l: Team = u["l"]
		var body := "%s[color=white]%s beat %s %d - %d[/color] %s		\n[font_size=13]The %s were rated %d OVR higher[/font_size]" % [
					UiKit.logo_bb(w, 26), UiKit.esc(w.name), UiKit.esc(l.name), m.games_for(w), m.games_for(l), UiKit.logo_bb(l, 26), UiKit.esc(l.nickname), u["gap"]]
		add.call(&"league", "UPSET  ·  " + hub.season.week_label(m.week).to_upper(), body, w.color, func(): hub.open("Match Recap", func(): return hub.pages.recap(m)))
	for n in hub.season.news.latest(12):
		var accent := Color("#14b8a6")
		var wire_logo := ""
		for ab in n.get("teams", []):
			var nt := hub.season.league.team_by_abbrev(ab)
			if nt != null:
				accent = nt.color
				wire_logo = UiKit.logo_bb(nt, 26)
				break
		add.call(&"league", "LEAGUE WIRE  ·  %s" % String(n.get("when", "")).to_upper(), wire_logo + "[color=white]%s[/color]\n[font_size=13]%s[/font_size]" % [
			UiKit.esc(String(n["headline"])), UiKit.esc(String(n["body"]))], accent, func(): hub.open("League News", hub.pages.news))
	for e in hub.season.trades.last_trades:
		add.call(&"league", "TRADE", "%s[color=white]%s[/color] <-> %s[color=white]%s[/color]\n[font_size=13]%s for %s[/font_size]" % [UiKit.logo_bb(e["a"], 26), e["a"].abbrev,
			UiKit.logo_bb(e["b"], 26), e["b"].abbrev, UiKit.esc(hub.pages._join_or_nothing(e["a_gave"])), UiKit.esc(hub.pages._join_or_nothing(e["b_gave"]))],
			Color("#f97316"), func(): hub.open("Trade Log", hub.pages.trade_log))
	var hist: Array = hub.season.fa.history
	for i in range(hist.size() - 1, maxi(-1, hist.size() - 9), -1):
		var e: Dictionary = hist[i]
		var so: Soldier = e["soldier"]
		add.call(&"league", "SIGNING", UiKit.logo_bb(e["team"], 26) + "[color=white]%s[/color] (%d OVR) to %s  ·  %s x %d yr" % [UiKit.esc(so.display_name()), so.best_ovr(),
			UiKit.esc(e["team"].name), Contracts.money(e["salary"]), e["years"]], Color("#14b8a6"), func(): hub.pages.open_player(so))
	for inj in hub.season.last_injuries:
		var so: Soldier = inj["soldier"]
		add.call(&"league", "INJURY", UiKit.logo_bb(inj["team"], 26) + "[color=white]%s[/color] (%s)  ·  %s, out %d wk%s" % [UiKit.esc(so.tag()), inj["team"].abbrev,
			inj["name"], inj["weeks"], "" if inj["weeks"] == 1 else "s"], UiKit.BAD, func(): hub.pages.open_player(so))
	for h in hub.pages._relations_news():
		add.call(&"league", "PLAYER STORY", h, Color("#a855f7"), func(): hub.open("League News", hub.pages.news))
	for r in hub.season.retirements_in(hub.season.year).slice(0, 6):
		var so: Soldier = r["soldier"]
		add.call(&"league", "RETIREMENT", (UiKit.logo_bb(r["team"], 26) if r["team"] != null else "") + "[color=white]%s[/color] retires at %d  ·  %s" % [
			UiKit.esc(so.display_name()), r["age"], UiKit.esc(r["team"].name) if r["team"] != null else "free agent"], Color("#94a3b8"), hub.open_retirements)
	# Prospects.
	if hub.draft_done() and hub.season.draft.is_complete():
		var top: Prospect = hub.season.draft.picks()[0]
		add.call(&"prospect", "%d DRAFT" % hub.season.draft.year, "[color=white]%s[/color] went #1 to %s  ·  see the full recap" % [
			UiKit.esc(top.soldier.full_name()), UiKit.esc(top.drafted_by.name)], UiKit.INFO, hub.open_draft_recap)
	var stories: Array = hub.season.draft.news.slice(maxi(0, hub.season.draft.news.size() - 12))
	stories.reverse()
	for n in stories:
		var pr: Prospect = n["prospect"]
		var kind: StringName = n["kind"]
		var col: Color = UiKit.GOOD if kind == &"rising" else (UiKit.BAD if kind == &"falling" else Color("#06b6d4"))
		var head := "STOCK UP" if kind == &"rising" else ("STOCK DOWN" if kind == &"falling" else "PROSPECT WATCH")
		add.call(&"prospect", "%s  ·  %s" % [head, hub.season.week_label(n["week"]).to_upper()], "[color=white]%s[/color]  [color=#8b97ab]%s, proj. %s[/color]\n[font_size=13]%s[/font_size]" % [
			UiKit.esc(pr.soldier.full_name()), Scheme.ROLE_NAMES[pr.listed_role], Draft.projection_text(pr.projected_rank), UiKit.esc(n["text"])], col,
			func(): hub.open(pr.soldier.full_name(), func(): return hub.pages.prospect(pr)))
	return out


## The playoff picture pane unlocks once the trade deadline passes.
func _playoff_pane_open() -> bool:
	return hub.season.phase == Season.PHASE_PLAYOFFS or (hub.season.phase == Season.PHASE_REGULAR and hub.season.week > Trades.DEADLINE_WEEK)


## Bottom of Home: the filterable news box; after the deadline, arrows flip to the playoff picture.
func _home_feed() -> Control:
	hub._feed_box = VBoxContainer.new()
	hub._feed_box.name = "HomeFeed"
	hub._feed_box.add_theme_constant_override("separation", 8)
	_fill_feed()
	return hub._feed_box


func _fill_feed() -> void:
	for c in hub._feed_box.get_children():
		hub._feed_box.remove_child(c)
		c.queue_free()
	var pane := hub.feed_pane if _playoff_pane_open() else 0
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	var title := UiKit.heading("Playoff Picture" if pane == 1 else "News", 22)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if _playoff_pane_open():
		for d in [["<", "FeedPrev"], [">", "FeedNext"]]:
			var b := UiKit.button(d[0], func(): _flip_feed(), 18)
			UiKit.style_skewed(b)
			b.name = d[1]
			b.custom_minimum_size = Vector2(52, 38)
			if d[0] == "<":
				head.add_child(b)
				head.add_child(title)
			else:
				head.add_child(b)
	else:
		head.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	if pane == 0:
		for f in hub.FEED_FILTERS:
			var key: StringName = f[0]
			var b := UiKit.button(f[1], func(): _set_feed_filter(key), 15)
			UiKit.style_skewed(b, Color(UiKit.PANEL, 0.8))
			b.toggle_mode = true
			b.button_pressed = hub.feed_filter == key
			if b.button_pressed:
				UiKit.style_primary(b)
			b.name = "Feed_" + String(key)
			head.add_child(b)
	else:
		var full := UiKit.button("Full Bracket", func(): hub.open("Playoff Picture", hub.pages.playoffs), 15)
		UiKit.style_skewed(full)
		head.add_child(full)
	hub._feed_box.add_child(head)
	var frame := PanelContainer.new()
	var sb := UiKit.flat(Color(UiKit.PANEL, 0.85), 4, 1, Color(1, 1, 1, 0.08))
	frame.add_theme_stylebox_override("panel", sb)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hub._feed_box.add_child(frame)
	# Sized by the week card beside it; the pane scrolls inside.
	var sc := ScrollContainer.new()
	frame.add_child(sc)
	if pane == 1:
		var c := CenterContainer.new()
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.add_child(hub.pages.bracket_view(true))
		sc.add_child(c)
		return
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	var n := 0
	for it in _feed_items():
		if hub.feed_filter == &"all" or it["cat"] == hub.feed_filter:
			var row := _feed_row(it)
			list.add_child(row)
			if n < 16:
				UiKit.fade_in(row, 0.02 * n, 0.22)
			n += 1
	if n == 0:
		list.add_child(FrontEnd.empty_note("Nothing here yet."))


func _set_feed_filter(key: StringName) -> void:
	hub.feed_filter = key
	_fill_feed()


func _flip_feed() -> void:
	hub.feed_pane = 1 - hub.feed_pane
	_fill_feed()


## A compact news card: team-colour stripe and tint, a coloured kicker and the story.
func _feed_row(it: Dictionary) -> Button:
	var accent: Color = it["accent"]
	var bright := UiKit.MUTED if accent.s < 0.12 else Color.from_hsv(accent.h, clampf(accent.s, 0.4, 0.9), maxf(accent.v, 0.85))
	var b := Button.new()
	UiKit.style_button(b, Color(UiKit.PANEL_HI, 0.8), bright, 4)
	b.custom_minimum_size = Vector2(0, 76)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_contents = true
	b.pressed.connect(it["cb"])
	var tint := UiKit.gradient_rect(Color(bright, 0.16), Color(bright, 0.0), false)
	tint.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.add_child(tint)
	var strip := ColorRect.new()
	strip.color = bright
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	strip.offset_right = 5
	b.add_child(strip)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 18
	v.offset_right = -12
	v.offset_top = 7
	v.offset_bottom = -7
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	v.add_child(UiKit.display(it["tag"], 15, bright))
	var body := UiKit.rich(it["body"], 15)
	body.add_theme_color_override("default_color", Color("#c3cad6"))
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	v.minimum_size_changed.connect(func():
		if is_instance_valid(b) and is_instance_valid(v):
			b.custom_minimum_size.y = maxf(76.0, v.get_combined_minimum_size().y + 14.0))
	return b
