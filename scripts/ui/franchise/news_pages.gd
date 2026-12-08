class_name NewsPages
extends RefCounted
## NewsPages: functions split out of franchise_pages.gd unchanged (see that file). `pages` is the original object.

var pages: FranchisePages

## Serif article text (Lora): body paragraphs, the dek and the pull quote.
func _serif(text: String, size := 19, color := FranchisePages.NEWS_INK, italic := false) -> RichTextLabel:
	UiKit.install_fonts()
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_theme_font_override("normal_font", UiKit.font_serif_italic if italic else UiKit.font_serif)
	r.add_theme_font_override("italics_font", UiKit.font_serif_italic)
	r.add_theme_font_override("bold_font", UiKit.font_serif_bold)
	for k in ["normal_font_size", "italics_font_size", "bold_font_size"]:
		r.add_theme_font_size_override(k, size)
	r.add_theme_color_override("default_color", color)
	r.add_theme_constant_override("line_separation", int(size * 0.45))
	r.text = text
	return r


func _news_rule(color := FranchisePages.NEWS_RULE, height := 1) -> ColorRect:
	var c := ColorRect.new()
	c.color = color
	c.custom_minimum_size = Vector2(0, height)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## One Weekly News issue laid out like a sports site's feature page: the paper's masthead, the
## kicker, headline, dek and byline, the story in a serif column with the pull quote set in after
## the second paragraph, a box-score/standings sidebar, the league roundup and issue navigation.
func news_article(i: int) -> Control:
	var nr := pages._season().newsroom
	var a := nr.issue(i)
	var outer := pages._row(0)
	outer.alignment = BoxContainer.ALIGNMENT_CENTER
	var v := pages._vbox(14)
	v.name = "NewsArticle"
	v.custom_minimum_size.x = FranchisePages.NEWS_MAIN_W + FranchisePages.NEWS_SIDE_W + 40
	outer.add_child(v)
	if a.is_empty():
		v.add_child(FrontEnd.empty_note("No issues yet. The first one comes out after your first week."))
		return outer
	# Masthead.
	var mast := pages._row(14)
	var paper := UiKit.display(String(a["paper"]).to_upper(), 34, Color.WHITE, true)
	mast.add_child(paper)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mast.add_child(sp)
	var stamp := UiKit.label("%d  -  %s  -  Issue %d" % [int(a["year"]), String(a["when"]), int(a["n"])], 15, UiKit.MUTED)
	stamp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mast.add_child(stamp)
	v.add_child(mast)
	v.add_child(_news_rule(UiKit.ACCENT, 3))
	# Head.
	var kicker := pages._row(14)
	kicker.add_child(UiKit.display(String(a["section"]), 18, UiKit.ACCENT))
	for tag in a.get("tags", []):
		var chip := UiKit.panel(Color(0.96, 0.62, 0.04, 0.18), 4)
		chip.add_child(UiKit.label(String(tag).to_upper(), 13, Color("#f59e0b")))
		kicker.add_child(chip)
	v.add_child(kicker)
	var head := UiKit.display(String(a["headline"]), 54, Color.WHITE, true)
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.custom_minimum_size.x = FranchisePages.NEWS_MAIN_W + FranchisePages.NEWS_SIDE_W
	v.add_child(head)
	if String(a["dek"]) != "":
		v.add_child(_serif(UiKit.esc(String(a["dek"])), 22, Color("#b8bfcc"), true))
	var by := pages._row(14)
	var byline := UiKit.rich("By [color=white]%s[/color]  [color=#8b97ab]|  %s staff writer[/color]" % [UiKit.esc(String(a["writer"])), UiKit.esc(String(a["paper"]))], 16)
	byline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	byline.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	by.add_child(byline)
	if String(a["grade"]) != "":
		var gp := UiKit.panel(pages._grade_color(String(a["grade"])).darkened(0.55), 4)
		gp.add_child(UiKit.display("GRADE  %s" % a["grade"], 18, Color.WHITE))
		by.add_child(gp)
	v.add_child(by)
	v.add_child(_news_rule())
	# Story and sidebar.
	var cols := pages._row(40)
	var main := pages._vbox(18)
	main.custom_minimum_size.x = FranchisePages.NEWS_MAIN_W
	var body: Array = a["body"]
	var pq: Dictionary = a["pull_quote"]
	for p in body.size():
		var text := _news_link_names(_news_kicker(UiKit.esc(String(body[p]))), a.get("links", []))
		if p == 0:
			text = "[b]%s[/b]  -  %s" % [UiKit.esc(String(a["dateline"])), text]
		var para := _serif(text)
		if text.contains("[url="):
			para.mouse_filter = Control.MOUSE_FILTER_PASS
			para.meta_clicked.connect(func(meta): _news_open_soldier(int(str(meta))))
		main.add_child(para)
		if p == mini(1, body.size() - 1) and not pq.is_empty():
			main.add_child(_news_pull_quote(pq))
	var roundup: Array = a["roundup"]
	if not roundup.is_empty():
		main.add_child(_news_rule())
		main.add_child(UiKit.display("AROUND THE LEAGUE", 22, Color.WHITE))
		for r in roundup:
			main.add_child(_serif("[b]%s.[/b] %s" % [UiKit.esc(String(r["head"])), UiKit.esc(String(r["text"]))], 17, Color("#cfd5df")))
	cols.add_child(main)
	var side := pages._vbox(16)
	side.custom_minimum_size.x = FranchisePages.NEWS_SIDE_W
	for box in a["sidebar"]:
		side.add_child(_news_box(box))
	cols.add_child(side)
	v.add_child(cols)
	v.add_child(_news_rule())
	v.add_child(_news_nav(i))
	return outer


## Bolds a leading "NEXT UP:"-style label of a notebook note.
func _news_kicker(text: String) -> String:
	var re := RegEx.create_from_string("^([A-Z][A-Z ]{2,22}):")
	var m := re.search(text)
	if m == null:
		return text
	return "[b][color=#f59e0b]%s[/color][/b]:%s" % [m.get_string(1), text.substr(m.get_end())]


## Wraps the names an issue used in [url] tags (the id as the link) so a click opens that soldier. Full names
## and last names are matched together, longest first; a last name shared by two soldiers is left alone.
func _news_link_names(text: String, links: Array) -> String:
	var ids := {}
	var lasts := {}
	for l: Dictionary in links:
		lasts[l["last"]] = int(lasts.get(l["last"], 0)) + 1
	for l: Dictionary in links:
		ids[UiKit.esc(String(l["name"]))] = int(l["id"])
		if int(lasts[l["last"]]) == 1:
			ids[UiKit.esc(String(l["last"]))] = int(l["id"])
	if ids.is_empty():
		return text
	var names: Array = ids.keys()
	names.sort_custom(func(a, b): return String(a).length() > String(b).length())
	var parts: Array = []
	for n in names:
		var s := String(n)
		for ch in ["\\", ".", "^", "$", "*", "+", "?", "(", ")", "[", "]", "{", "}", "|"]:
			s = s.replace(ch, "\\" + ch)
		parts.append(s)
	var re := RegEx.create_from_string("(?<![\\w\\[=])(" + "|".join(parts) + ")(?![\\w])")
	var found := re.search_all(text)
	for i in range(found.size() - 1, -1, -1):
		var m := found[i]
		text = text.substr(0, m.get_start()) + "[url=%d]%s[/url]" % [ids[m.get_string()], m.get_string()] + text.substr(m.get_end())
	return text


## Opens the page of a soldier named in an issue (anyone still on a roster or in free agency).
func _news_open_soldier(id: int) -> void:
	var league := pages._season().league
	for t in league.teams:
		for so in t.roster:
			if so.id == id:
				pages.open_player(so)
				return
	for so in league.free_agents:
		if so.id == id:
			pages.open_player(so)
			return


func _news_pull_quote(pq: Dictionary) -> Control:
	var row := pages._row(18)
	var bar := ColorRect.new()
	bar.color = UiKit.ACCENT
	bar.custom_minimum_size = Vector2(5, 0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)
	var q := pages._vbox(8)
	q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	q.add_child(_serif("\u201c%s\u201d" % UiKit.esc(String(pq["text"])), 27, Color.WHITE, true))
	q.add_child(UiKit.display(String(pq["who"]).to_upper(), 17, UiKit.ACCENT))
	row.add_child(q)
	var m := MarginContainer.new()
	for side in ["top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 10)
	m.add_child(row)
	return m


## A sidebar box: title strip and label / value rows. "*" marks the user's club in a table.
func _news_box(box: Dictionary) -> Control:
	var p := UiKit.panel(Color(1, 1, 1, 0.04), 6)
	var v := pages._vbox(6)
	v.add_child(UiKit.display(String(box["title"]).to_upper(), 17, UiKit.ACCENT))
	v.add_child(_news_rule())
	for r in box["rows"]:
		var row := pages._row(10)
		var lab := String(r[0])
		var ours := lab.ends_with("*")
		var color := Color.WHITE if ours else FranchisePages.NEWS_INK
		var l := UiKit.label(lab.trim_suffix("*").strip_edges(), 15, color)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(l)
		var val := UiKit.label(String(r[1]).strip_edges(), 15, UiKit.ACCENT if ours else UiKit.MUTED)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(val)
		v.add_child(row)
	p.add_child(v)
	return p


## Older / All issues / Newer. Paging replaces the page so Back still returns to where he came from.
func _news_nav(i: int) -> Control:
	var nr := pages._season().newsroom
	var row := pages._row(12)
	var go := func(j: int) -> void:
		nr.mark_read(j)
		pages.hub.replace("Weekly News", func(): return news_article(j))
	var older := UiKit.button("<  Older", go.bind(i - 1), 16)
	older.disabled = i <= 0
	row.add_child(older)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	row.add_child(UiKit.button("All Issues", func(): pages.hub.open("News Archive", news_archive), 16))
	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp2)
	var newer := UiKit.button("Newer  >", go.bind(i + 1), 16)
	newer.disabled = i >= nr.count() - 1
	row.add_child(newer)
	return row


## Every issue, newest first, grouped by season. Unread issues carry a NEW tag.
func news_archive() -> Control:
	var nr := pages._season().newsroom
	var v := pages._vbox(8)
	if nr.count() == 0:
		v.add_child(FrontEnd.empty_note("No issues yet. The first one comes out after your first week."))
		return v
	var year := -1
	for i in range(nr.count() - 1, -1, -1):
		var a := nr.issue(i)
		if int(a["year"]) != year:
			year = int(a["year"])
			v.add_child(pages._section("%d  -  %s" % [year, String(a["paper"])]))
		var tag := "" if nr.is_read(i) else "[color=#38bdf8]NEW[/color]  "
		var grade := ("   [color=%s]%s[/color]" % [UiKit.hex(pages._grade_color(String(a["grade"]))), a["grade"]]) if String(a["grade"]) != "" else ""
		var idx := i
		var b := UiKit.button("", func(): pages.hub.open_news(idx), 16)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 52
		var r := UiKit.rich("%s[color=#8b97ab]%s[/color]   [color=white]%s[/color]%s" % [tag, UiKit.esc(String(a["when"])), UiKit.esc(String(a["headline"])), grade], 17)
		r.set_anchors_preset(Control.PRESET_FULL_RECT)
		r.offset_left = 14
		r.offset_top = 14
		r.autowrap_mode = TextServer.AUTOWRAP_OFF
		b.add_child(r)
		v.add_child(b)
	return v


## Offseason recap: what happened in one finished step (re-signing, the draft, each free-agency
## day, the final preseason signings). A button row switches step; the default is the latest.
func offseason_recap(step := "") -> Control:
	var s := pages._season()
	var steps := s.news.digest_steps(s)
	var v := pages._vbox(12)
	if steps.is_empty():
		v.add_child(FrontEnd.empty_note("Nothing to recap yet. Recaps appear after each offseason step."))
		return v
	if not steps.has(step):
		step = pages._recap_step if steps.has(pages._recap_step) else steps[-1]
	pages._recap_step = step
	var tabs := pages._row(8)
	for st in steps:
		var pick: String = st
		tabs.add_child(pages._seg(pick, pick == step, func(): pages.hub.replace("Offseason Recap", func(): return offseason_recap(pick)), 15))
	v.add_child(tabs)
	var d := s.news.digest(s, step)
	v.add_child(UiKit.label("%d %s  -  %s" % [d["year"], step, s.news.digest_summary(s, step)], 16, UiKit.MUTED))
	var stories: Array = d["stories"]
	# Soldiers a story is already about; their rows are left out of the lists below.
	var told := {}
	if not stories.is_empty():
		v.add_child(pages._section("STORIES"))
		for n in stories:
			v.add_child(pages._wire_panel(n))
			if int(n["soldier_id"]) > 0:
				told[int(n["soldier_id"])] = true
	var picks: Array = (d["picks"] as Array).slice(0, s.league.teams.size())
	if not picks.is_empty():
		v.add_child(pages._section("FIRST ROUND"))
		for p: Prospect in picks:
			v.add_child(_recap_row("[color=#8b97ab]#%d[/color]  %s[color=white]%s[/color] (%d OVR, age %d)  to %s" % [
				p.pick_number, UiKit.logo_bb(p.drafted_by, 22), UiKit.esc(p.soldier.display_name()), p.soldier.best_ovr(), p.soldier.age,
				UiKit.esc(p.drafted_by.name)], p.soldier))
		v.add_child(UiKit.button("Full draft recap", pages.hub.open_draft_recap, 15))
	var resigned: Array = d["resigned"]
	_recap_section(v, "RE-SIGNED", resigned, func(r: Dictionary) -> Control:
		var so: Soldier = r["soldier"]
		return _recap_row("%s[color=white]%s[/color] (%d OVR)  re-signed with %s  -  %s x %d yr" % [UiKit.logo_bb(r["team"], 22),
			UiKit.esc(so.display_name()), so.best_ovr(), UiKit.esc(r["team"].name), Contracts.money(r["salary"]), r["years"]], so), told, "ALSO RE-SIGNED")
	_recap_section(v, "RETIRED", d["retired"], func(r: Dictionary) -> Control:
		var so: Soldier = r["soldier"]
		var t: Team = r["team"]
		return _recap_row("%s[color=white]%s[/color] (%d OVR, age %d)  retires  -  %s" % [UiKit.logo_bb(t, 22) if t != null else "",
			UiKit.esc(so.display_name()), r["ovr"], r["age"], UiKit.esc(t.name) if t != null else "free agent"], so), told, "ALSO RETIRED")
	_recap_section(v, "HIT THE MARKET", d["market"], func(m: Dictionary) -> Control:
		var so: Soldier = m["soldier"]
		return _recap_row("%s[color=white]%s[/color] (%d OVR, age %d)  left %s" % [UiKit.logo_bb(m["team"], 22),
			UiKit.esc(so.display_name()), so.best_ovr(), so.age, UiKit.esc(m["team"].name)], so), told, "ALSO ON THE MARKET")
	_recap_section(v, "SIGNINGS", d["signings"], func(e: Dictionary) -> Control:
		var so: Soldier = e["soldier"]
		var from := s.league.team_by_abbrev(so.former_team)
		var you := "[color=#14b8a6]YOUR TEAM[/color]  " if e["user"] else ""
		return _recap_row("%s%s[color=white]%s[/color] (%d OVR)  to %s%s  -  %s x %d yr" % [you, UiKit.logo_bb(e["team"], 22),
			UiKit.esc(so.display_name()), so.best_ovr(), UiKit.esc(e["team"].name),
			(" (from %s)" % from.abbrev) if from != null and from != e["team"] else "", Contracts.money(e["salary"]), e["years"]], so), told, "OTHER SIGNINGS")
	_recap_section(v, "CUTS", d["cuts"], func(m: Dictionary) -> Control:
		var so: Soldier = m["soldier"]
		return _recap_row("[color=#ef4444]CUT[/color]  %s[color=white]%s[/color] released %s (%d OVR, age %d)" % [UiKit.logo_bb(m["team"], 22),
			UiKit.esc(m["team"].name), UiKit.esc(so.display_name()), so.best_ovr(), so.age], so), told, "OTHER CUTS")
	var trades: Array = d["trades"]
	if not trades.is_empty():
		v.add_child(pages._section("TRADES"))
		for e in trades:
			var tp := UiKit.panel(UiKit.PANEL, 8)
			tp.add_child(UiKit.rich(trade_headline(e), 16))
			v.add_child(tp)
	if v.get_child_count() <= 3 and stories.is_empty():
		v.add_child(UiKit.label("A quiet step: nothing worth reporting.", 17, UiKit.MUTED))
	return v


## A titled list of recap rows (first RECAP_ROWS, then a count); `row` builds one entry's control.
## Entries about a soldier in `told` (he already has a story above) are left out, and the list
## is then titled `rest_title`. Rows for the user's own team always stay.
func _recap_section(v: VBoxContainer, title: String, list: Array, row: Callable, told := {}, rest_title := "") -> void:
	var rest := list.filter(func(e: Dictionary):
		var t: Team = e.get("team")
		return not told.has(e["soldier"].id) or (t != null and t.user_controlled))
	if rest.size() < list.size() and rest_title != "":
		title = rest_title
	list = rest
	if list.is_empty():
		return
	v.add_child(pages._section(title))
	for i in mini(list.size(), FranchisePages.RECAP_ROWS):
		v.add_child(row.call(list[i]))
	if list.size() > FranchisePages.RECAP_ROWS:
		v.add_child(UiKit.label("... and %d more" % (list.size() - FranchisePages.RECAP_ROWS), 14, UiKit.MUTED))


## One clickable recap line that opens the soldier's page.
func _recap_row(bb: String, s: Soldier) -> Control:
	var r := UiKit.rich(bb, 16)
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	return pages._click_wrap(r, func(): pages.open_player(s), 36)


## BBCode news line for one trade log entry, with player reactions.
func trade_headline(e: Dictionary) -> String:
	var a: Team = e["a"]
	var b: Team = e["b"]
	var t := "[color=#f97316]TRADE[/color]  [color=#8b97ab]%d %s[/color]   [color=white]%s[/color] send %s to [color=white]%s[/color] for %s." % [
		e["year"], e["when"], UiKit.esc(a.name), UiKit.esc(pages._join_or_nothing(e["a_gave"])), UiKit.esc(b.name), UiKit.esc(pages._join_or_nothing(e["b_gave"]))]
	for r in e["reactions"]:
		var so: Soldier = r["soldier"]
		match r["mood"]:
			"upset":
				t += "\n   [color=#ef4444]%s is upset to leave %s.[/color]" % [UiKit.esc(so.display_name()), r["from"].abbrev]
			"relieved":
				t += "\n   [color=#22c55e]%s got the fresh start he asked for.[/color]" % UiKit.esc(so.display_name())
			"thrilled":
				t += "\n   [color=#22c55e]%s is thrilled to join a stronger team.[/color]" % UiKit.esc(so.display_name())
	return t
