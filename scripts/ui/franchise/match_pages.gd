class_name MatchPages
extends RefCounted
## MatchPages: functions split out of franchise_pages.gd unchanged (see that file). `pages` is the original object.

var pages: FranchisePages

## The match's weather chip under a header line: this week's unplayed fixtures (the forecast is a
## surprise until match week) and played ones (what it was). Nothing when clear.
func _add_weather_chip(parent: Control, m: ScheduledMatch) -> void:
	if not m.is_played() and m.week != pages._season().week:
		return
	var chip := UiKit.weather_chip(m.shown_weather())
	if chip == null:
		return
	chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(chip)


const MATCHUP_ROW_H := 262.0


## Pre-match screen for the user's fixture. One framed division: the away card over the home card (flush), each a name
## plate with an OUTFIT dropdown and the starting five live on a lit stage over the zoomed team logo, and the per-game
## comparison beside them; a clash chip straddles the seam when the picked kits look alike. MATCH OPTIONS below: Play
## (player mode), Watch, Sim. The picks live in hub.outfit_picks and are worn only in the watched / played match.
func matchup(m: ScheduledMatch) -> Control:
	var s := pages._season()
	var hub = pages.hub
	var v := pages._vbox(12)
	v.add_child(UiKit.label("%s  -  AT %s  -  BEST OF 3:  TDM  -  KING OF THE HILL  -  TDM SUDDEN DEATH" % [s.week_label(m.week).to_upper(), m.field().venue.to_upper()], 16, UiKit.MUTED))
	_add_weather_chip(v, m)
	var div := PanelContainer.new()
	div.add_theme_stylebox_override("panel", _pad_box(UiKit.flat(Color(0.03, 0.035, 0.05, 0.9), 12, 1, Color(1, 1, 1, 0.14)), 10))
	v.add_child(div)
	var body := pages._row(10)
	div.add_child(body)
	var left := Control.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.8
	left.custom_minimum_size.y = MATCHUP_ROW_H * 2
	body.add_child(left)
	var cards := VBoxContainer.new()
	cards.add_theme_constant_override("separation", 0)
	cards.set_anchors_preset(Control.PRESET_FULL_RECT)
	left.add_child(cards)
	var kits: Array = TeamKit.picked_outfits(m.home, m.away, hub.outfit_picks)
	var use_3d: bool = s.settings.viewer_3d
	var away_row := _matchup_row(m, m.away, true, kits[1], use_3d)
	var home_row := _matchup_row(m, m.home, false, kits[0], use_3d)
	cards.add_child(away_row)
	cards.add_child(home_row)
	var chip := _clash_chip()
	left.add_child(chip)
	var refresh := func():
		var k: Array = TeamKit.picked_outfits(m.home, m.away, hub.outfit_picks)
		away_row.get_meta(&"stage").set_kit(k[1])
		home_row.get_meta(&"stage").set_kit(k[0])
		chip.visible = TeamKit.clashes(k[0], k[1])
	for row in [away_row, home_row]:
		var ob: OptionButton = row.get_meta(&"outfit")
		var t: Team = row.get_meta(&"team")
		ob.item_selected.connect(func(i: int):
			if i == TeamKit.Style.AUTO:
				hub.outfit_picks.erase(t.abbrev)
			else:
				hub.outfit_picks[t.abbrev] = i
			refresh.call())
	chip.visible = TeamKit.clashes(kits[0], kits[1])
	body.add_child(_tale_of_tape(m))
	v.add_child(_match_options(m))
	return v


func _pad_box(sb: StyleBoxFlat, pad: int) -> StyleBoxFlat:
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb


## Centred on the seam between the two cards, overlapping both.
func _clash_chip() -> Control:
	var chip := PanelContainer.new()
	chip.name = "ClashChip"
	chip.add_theme_stylebox_override("panel", UiKit.flat(Color(0.32, 0.05, 0.06, 0.97), 16, 2, Color(1, 0.45, 0.45)))
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mc := MarginContainer.new()
	mc.add_theme_constant_override("margin_left", 14)
	mc.add_theme_constant_override("margin_right", 16)
	mc.add_theme_constant_override("margin_top", 5)
	mc.add_theme_constant_override("margin_bottom", 5)
	chip.add_child(mc)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	mc.add_child(hb)
	hb.add_child(UiKit.display("!", 18, Color(1, 0.75, 0.3)))
	hb.add_child(UiKit.label("KITS CLASH  -  outfits look alike", 14, Color(1, 0.9, 0.9)))
	chip.set_anchors_preset(Control.PRESET_CENTER)
	chip.grow_horizontal = Control.GROW_DIRECTION_BOTH
	chip.grow_vertical = Control.GROW_DIRECTION_BOTH
	chip.z_index = 10
	return chip


## MATCH OPTIONS: Play (player mode), Watch and Sim, all solid buttons.
func _match_options(m: ScheduledMatch) -> Control:
	var s := pages._season()
	var h := pages._row(20)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	var lbl := UiKit.display("MATCH OPTIONS", 18, UiKit.MUTED)
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(lbl)
	var why: String = pages.hub.play_block_reason(m)
	var play := UiKit.primary_button("PLAY", func(): pages.hub.play_match(m), 28)
	play.name = "PlayButton"
	play.custom_minimum_size = Vector2(280, 60)
	play.disabled = why != ""
	play.tooltip_text = why if why != "" else ("Play your soldier first person in the 3D match. The result counts; Esc to pause or sim the rest."
		if s.player_mode else "Pick one of your five and play him first person in the 3D match. You still make the subs at the breaks, then pick again. The result counts.")
	h.add_child(play)
	var watch := UiKit.primary_button("WATCH", func(): pages.hub.watch_match(m), 28)
	watch.name = "WatchButton"
	watch.custom_minimum_size = Vector2(280, 60)
	watch.tooltip_text = "Watch the match live in the 3D broadcast."
	h.add_child(watch)
	var sim := Button.new()
	sim.name = "SimButton"
	sim.text = "SIM"
	sim.custom_minimum_size = Vector2(280, 60)
	sim.tooltip_text = "Simulate the match instantly and go to the week's results."
	_style_solid(sim)
	sim.add_theme_font_size_override("font_size", 28)
	UiKit._hook_pop(sim)
	sim.pressed.connect(pages.hub.sim_week)
	h.add_child(sim)
	return h


## A filled, bordered, skewed slate button: as clearly a button as the accent primary, but secondary.
func _style_solid(b: Button) -> void:
	var mk := func(bg: Color, bc: Color) -> StyleBoxFlat:
		var sb := UiKit.flat(bg, 3, 2, bc)
		sb.skew = Vector2(UiKit.SKEW, 0)
		sb.shadow_color = Color(0, 0, 0, 0.45)
		sb.shadow_size = 6
		sb.shadow_offset = Vector2(0, 3)
		return sb
	b.add_theme_stylebox_override("normal", mk.call(Color(0.24, 0.26, 0.32), Color(0.75, 0.78, 0.85)))
	b.add_theme_stylebox_override("hover", mk.call(Color(0.32, 0.34, 0.42), Color.WHITE))
	b.add_theme_stylebox_override("focus", mk.call(Color(0.32, 0.34, 0.42), Color.WHITE))
	b.add_theme_stylebox_override("pressed", mk.call(Color(0.18, 0.19, 0.24), Color.WHITE))
	b.add_theme_stylebox_override("disabled", mk.call(Color(0.14, 0.15, 0.18), Color(1, 1, 1, 0.2)))
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	UiKit.install_fonts()
	b.add_theme_font_override("font", UiKit.font_display)


## The per-game comparison: both clubs' stats and league ranks as split bars.
func _tale_of_tape(m: ScheduledMatch) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _pad_box(UiKit.flat(Color(1, 1, 1, 0.03), 8), 18))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := pages._vbox(16)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(v)
	var ttl := UiKit.display("TALE OF THE TAPE", 20, Color.WHITE)
	ttl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(ttl)
	var hd := pages._row(10)
	hd.add_child(UiKit.team_logo(m.away, 40))
	hd.add_child(UiKit.display(m.away.abbrev, 22, UiKit.accent_of(m.away)))
	var cap := UiKit.label("PER GAME  (LEAGUE RANK)", 12, UiKit.MUTED)
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hd.add_child(cap)
	hd.add_child(UiKit.display(m.home.abbrev, 22, UiKit.accent_of(m.home)))
	hd.add_child(UiKit.team_logo(m.home, 40))
	v.add_child(hd)
	for row in pages.hub.compare_rows(m.away, m.home):
		v.add_child(pages.hub.compare_bar(row, UiKit.accent_of(m.away), UiKit.accent_of(m.home)))
	return p


## One team's card: the zoomed logo behind a left scrim, the name plate + outfit dropdown, and the lit five.
## Metas: &"team", &"outfit" (the OptionButton), &"stage" (the LineupStage).
func _matchup_row(m: ScheduledMatch, t: Team, away: bool, kit: Dictionary, use_3d: bool) -> Control:
	var p := Panel.new()
	p.name = "AwayRow" if away else "HomeRow"
	p.custom_minimum_size.y = MATCHUP_ROW_H
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p.clip_contents = true
	var sb := UiKit.flat(t.color.darkened(0.86), 0)
	if away:
		sb.corner_radius_top_left = 8
		sb.corner_radius_top_right = 8
	else:
		sb.corner_radius_bottom_left = 8
		sb.corner_radius_bottom_right = 8
	sb.border_width_left = 5
	sb.border_color = t.color
	p.add_theme_stylebox_override("panel", sb)
	var tex := UiKit.logo_tex(t.abbrev)
	if tex:
		var lg := TextureRect.new()
		lg.texture = tex
		lg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		lg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		lg.set_anchors_preset(Control.PRESET_FULL_RECT)
		lg.offset_top = -MATCHUP_ROW_H * 0.5
		lg.offset_bottom = MATCHUP_ROW_H * 0.5
		lg.modulate = Color(1, 1, 1, 0.55)
		lg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(lg)
	var scrim := TextureRect.new()
	var gt := GradientTexture2D.new()
	var gr := Gradient.new()
	gr.offsets = PackedFloat32Array([0.0, 0.3, 0.45, 1.0])
	gr.colors = PackedColorArray([Color(0, 0, 0, 0.9), Color(0, 0, 0, 0.6), Color(0, 0, 0, 0.2), Color(0, 0, 0, 0.2)])
	gt.gradient = gr
	gt.width = 256
	gt.height = 4
	scrim.texture = gt
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(scrim)
	var h := HBoxContainer.new()
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.add_theme_constant_override("separation", 0)
	p.add_child(h)
	var ob := _outfit_picker(m, t, away)
	h.add_child(_matchup_plate(m, t, away, ob))
	var stage := LineupStage.make(t, kit, func(so: Soldier): pages.open_player(so), use_3d)
	h.add_child(stage)
	p.set_meta(&"team", t)
	p.set_meta(&"outfit", ob)
	p.set_meta(&"stage", stage)
	return p


func _matchup_plate(m: ScheduledMatch, t: Team, away: bool, ob: OptionButton) -> Control:
	var s := pages._season()
	var mc := MarginContainer.new()
	mc.custom_minimum_size.x = 290
	for k in ["left", "right", "top", "bottom"]:
		mc.add_theme_constant_override("margin_" + k, 20)
	var v := pages._vbox(6)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	mc.add_child(v)
	var top := pages._row(12)
	top.add_child(UiKit.team_logo(t, 60))
	var nv := pages._vbox(-2)
	nv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nv.add_child(UiKit.label("AWAY" if away else "HOME", 13, UiKit.MUTED))
	nv.add_child(UiKit.display(t.name.to_upper(), 24, Color.WHITE))
	top.add_child(nv)
	v.add_child(top)
	var opp: Team = m.home if away else m.away
	var edge: float = t.scheme.edge_vs(opp.scheme)
	v.add_child(UiKit.label("%s   -   OVR %d   -   %s" % [s.record_text(t), t.team_ovr(), t.scheme.display_name], 14,
		UiKit.GOOD if edge > 0 else (UiKit.BAD if edge < 0 else UiKit.MUTED)))
	var sp := Control.new()
	sp.custom_minimum_size.y = 6
	v.add_child(sp)
	v.add_child(UiKit.label("OUTFIT", 12, UiKit.MUTED))
	v.add_child(ob)
	return mc


## Auto (the clash-safe default) / Primary / Secondary / Black / White, each with a main + trim swatch.
func _outfit_picker(m: ScheduledMatch, t: Team, away: bool) -> OptionButton:
	var ob := OptionButton.new()
	ob.name = "AwayOutfit" if away else "HomeOutfit"
	ob.custom_minimum_size = Vector2(230, 40)
	ob.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	ob.add_theme_font_size_override("font_size", 16)
	ob.add_theme_stylebox_override("normal", UiKit.flat(Color(0.05, 0.06, 0.09, 0.92), 6, 1, Color(1, 1, 1, 0.22)))
	ob.add_theme_stylebox_override("hover", UiKit.flat(Color(0.08, 0.09, 0.13, 0.95), 6, 1, UiKit.ACCENT))
	ob.add_theme_stylebox_override("focus", UiKit.flat(Color(0.08, 0.09, 0.13, 0.95), 6, 1, UiKit.ACCENT))
	ob.get_popup().add_theme_font_size_override("font_size", 16)
	ob.tooltip_text = "What %s wear in this match. Auto keeps the two sides apart; looks only, the result is not affected." % t.name
	var auto_kit: Dictionary = TeamKit.auto_outfits(m.home, m.away)[1 if away else 0]
	for i in TeamKit.STYLE_NAMES.size():
		var k: Dictionary = auto_kit if i == TeamKit.Style.AUTO else TeamKit.kit_for(t, i, away)
		ob.add_icon_item(_swatch(k), "Auto  (match-safe)" if i == TeamKit.Style.AUTO else TeamKit.STYLE_NAMES[i], i)
	ob.select(pages.hub.outfit_picks.get(t.abbrev, TeamKit.Style.AUTO))
	return ob


func _swatch(k: Dictionary) -> Texture2D:
	var img := Image.create(30, 18, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0.35))
	img.fill_rect(Rect2i(1, 1, 20, 16), k["main"])
	img.fill_rect(Rect2i(21, 1, 8, 16), k["trim"])
	return ImageTexture.create_from_image(img)


## Wraps `content` in a flat button (content ignores the mouse) so the whole row is clickable.
func _click_wrap(content: Control, cb: Callable, height: float) -> Button:
	var b := Button.new()
	UiKit.style_button(b, Color(0, 0, 0, 0), UiKit.ACCENT, 6)
	b.add_theme_stylebox_override("normal", UiKit.flat(Color(0, 0, 0, 0), 6))
	b.add_theme_stylebox_override("hover", UiKit.flat(UiKit.PANEL_HI, 6, 2, UiKit.ACCENT.darkened(0.3)))
	b.custom_minimum_size.y = height
	UiKit._hook_pop(b)
	content.set_anchors_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 4
	content.offset_right = -8
	_ignore_mouse(content)
	b.add_child(content)
	b.pressed.connect(cb)
	return b


func _ignore_mouse(c: Control) -> void:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for ch in c.get_children():
		if ch is Control:
			_ignore_mouse(ch)


func preview(m: ScheduledMatch) -> Control:
	var s := pages._season()
	var v := pages._vbox(8)
	var meta := pages._row(14)
	meta.add_child(UiKit.label("%s  -  %s" % [s.week_label(m.week).to_upper(), "at %s (%s)" % [m.field().venue, m.home.name]], 16, UiKit.MUTED))
	v.add_child(meta)
	_add_weather_chip(v, m)
	var h := pages._row(18)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var side := func(t: Team) -> Control:
		var col := pages._vbox(6)
		col.custom_minimum_size.x = 410
		var head := pages._row(12)
		head.add_child(UiKit.team_logo(t, 64))
		var hv := pages._vbox(0)
		hv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hv.add_child(UiKit.display(t.name.to_upper(), 28, Color.WHITE))
		hv.add_child(UiKit.label("Record %s   -   OVR %d" % [s.record_text(t), t.team_ovr()], 15, UiKit.MUTED))
		var opp: Team = m.home if t == m.away else m.away
		var edge: float = t.scheme.edge_vs(opp.scheme)
		var sl := UiKit.label("Scheme: %s%s" % [t.scheme.display_name,
			("   (%s)" % ("edge" if edge > 0 else "disadvantage")) if edge != 0.0 else ""],
			15, UiKit.GOOD if edge > 0 else (UiKit.BAD if edge < 0 else UiKit.MUTED))
		sl.tooltip_text = "%s vs %s\n%s" % [t.scheme.display_name, opp.scheme.display_name, t.scheme.blurb()]
		sl.mouse_filter = Control.MOUSE_FILTER_PASS
		hv.add_child(sl)
		head.add_child(hv)
		col.add_child(head)
		var rows: Array = []
		var colors := {}
		var starters: Array = []
		for sid in t.scheme.slot_ids():
			var so: Soldier = t.lineup[sid]
			var ovr: int = t.ovr_in_slot(so, sid)
			colors[rows.size()] = {2: UiKit.ovr_color(ovr)}
			rows.append([sid, so.full_name(), ovr])
			starters.append(so)
		col.add_child(UiKit.table(["SLOT", "STARTER", "OVR"], rows, [56, 230, 56], {}, colors, func(i: int): pages.open_player(starters[i])))
		return col
	h.add_child(side.call(m.away))
	var cmp := pages._vbox(8)
	cmp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cmp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var cap := UiKit.label("%s  vs  %s  -  PER GAME (LEAGUE RANK)" % [m.away.abbrev, m.home.abbrev], 14, UiKit.MUTED)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cmp.add_child(cap)
	for row in pages.hub.compare_rows(m.away, m.home):
		cmp.add_child(pages.hub.compare_bar(row, UiKit.accent_of(m.away), UiKit.accent_of(m.home)))
	h.add_child(cmp)
	h.add_child(side.call(m.home))
	v.add_child(h)
	if not m.is_played() and m.week == s.week and m.involves(s.user_team()):
		var play := UiKit.primary_button("Play %s  >>" % s.week_label(m.week), pages.hub.advance, 22)
		UiKit.dock_footer(v, UiKit.nav_footer(play))
	return v


func recap(m: ScheduledMatch) -> Control:
	var r := m.result
	var v := pages._vbox(8)
	var user := pages._season().user_team()
	v.add_child(match_summary(m, user if m.involves(user) else null))
	_add_weather_chip(v, m)
	for rec: Dictionary in m.records:
		v.add_child(UiKit.label(_record_banner(rec), 16, UiKit.ACCENT))
	var modes := pages._row(6)
	for o in [[false, "Summary"], [true, "Full Box Score"]]:
		var want: bool = o[0]
		var b := Button.new()
		b.text = String(o[1]).to_upper()
		b.custom_minimum_size = Vector2(0, 32)
		UiKit.style_tab(b, pages._recap_full == want, 16)
		b.pressed.connect(func():
			pages._recap_full = want
			pages.hub.refresh_current())
		modes.add_child(b)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	modes.add_child(sp)
	modes.add_child(_pbp_button(m))
	v.add_child(modes)
	if not pages._recap_full:
		var panes := pages._row(16)
		panes.alignment = BoxContainer.ALIGNMENT_CENTER
		panes.add_child(_box_pane(m, m.away, "AWAY"))
		panes.add_child(_box_pane(m, m.home, "HOME"))
		v.add_child(panes)
		return v
	for t in [m.away, m.home]:
		v.add_child(pages._section("%s BOX SCORE" % t.name.to_upper()))
		var rows: Array = []
		var colors := {}
		var ids: Array = []
		var players: Array = []
		for sid in r.box:
			if r.box[sid]["team"] == r.teams.find(t):
				ids.append(sid)
		ids.sort_custom(func(a, b): return MatchResult.impact(r.box[a]) > MatchResult.impact(r.box[b]))
		for sid in ids:
			var line: Dictionary = r.box[sid]
			var so := pages._soldier(sid)
			var hit: float = 100.0 * line["hits"] / max(1, line["shots"])
			players.append(so)
			if sid == r.mvp_id:
				colors[rows.size()] = {1: UiKit.ACCENT}
			rows.append([line["slot"], (so.tag() if so else "?") + (" (MVP)" if sid == r.mvp_id else ""),
				line["kills"], line["deaths"], line["assists"], line.get("saves", 0), line.get("wipes", 0),
				MatchEngine._fmt_secs(line.get("hill_s", 0.0)), line.get("caps", 0), int(line["damage"]), "%d%%" % hit,
				line["headshots"], line["clutches"]])
		v.add_child(UiKit.table(["SLOT", "PLAYER", "K", "D", "A", "SAVES", "WIPES", "HILL", "CAPS", "DMG", "HIT%", "HS", "CLUTCH"], rows,
			[60, 220, 40, 40, 40, 56, 56, 56, 50, 60, 56, 40, 60], {}, colors, func(i: int):
				if players[i] != null:
					pages.open_player(players[i])))
	return v


## One line for a league record broken in a match: who, how much, and what it passed.
func _record_banner(rec: Dictionary) -> String:
	var text := "LEAGUE RECORD  -  %s: %s %s" % [rec["name"], StatRegistry.format(rec, rec["value"]), rec["noun"]]
	if rec["phase"] == StatRegistry.PHASE_PLAYOFFS:
		text += "  (playoff record)"
	var prev: Dictionary = rec["previous"]
	if not prev.is_empty():
		text += "  -  previous %s" % StatRegistry.format(rec, prev["value"])
	return text


func _pbp_button(m: ScheduledMatch) -> Button:
	var b := UiKit.button("Play-by-Play  >>", func(): pages.hub.open("Play-by-Play", func(): return play_by_play(m)), 17)
	b.custom_minimum_size = Vector2(220, 36)
	return b


## Score header (series score, game-by-game strip) over the two starting fives side by side,
## away on the left and home on the right. `persp` (the user's team) adds VICTORY / DEFEAT.
func match_summary(m: ScheduledMatch, persp: Team = null) -> Control:
	var r := m.result
	var s := pages._season()
	var v := pages._vbox(8)
	var top_text := "%s   -   FINAL" % s.week_label(m.week).to_upper()
	if persp != null:
		var won := m.winner() == persp
		top_text = "[color=%s][b]%s[/b][/color]   [color=#8b97ab]%s[/color]" % [UiKit.hex(UiKit.GOOD if won else UiKit.BAD), "VICTORY" if won else "DEFEAT", top_text]
	else:
		top_text = "[color=#8b97ab]%s[/color]" % top_text
	var verdict := UiKit.rich("[center][font_size=20]%s[/font_size][/center]" % top_text, 18)
	v.add_child(verdict)
	if persp != null:
		Fx.stamp(verdict, 0.9, 1.25)
	var card := PanelContainer.new()
	var csb := UiKit.flat(UiKit.PANEL, 2, 1, Color(1, 1, 1, 0.1))
	csb.set_content_margin_all(0)
	card.add_theme_stylebox_override("panel", csb)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.clip_contents = true
	var bd := UiKit.backdrop(UiKit.banner_of(m.away), UiKit.banner_of(m.home), true, UiKit.ACCENT)
	bd.two_tone = true
	bd.mid = UiKit.PANEL.darkened(0.3)
	card.add_child(bd)
	var head := pages._row(26)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_child(_summary_side(m, m.away, "AWAY"))
	var sc := UiKit.display("%d  -  %d" % [m.games_for(m.away), m.games_for(m.home)], 60, Color.WHITE, true)
	sc.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sc.size_flags_vertical = Control.SIZE_FILL
	sc.custom_minimum_size.x = 220
	sc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	Fx.count_pair(sc, m.games_for(m.away), m.games_for(m.home), "%d  -  %d", 0.7, 0.25)
	head.add_child(sc)
	head.add_child(_summary_side(m, m.home, "HOME"))
	var hm := MarginContainer.new()
	hm.add_theme_constant_override("margin_top", 8)
	hm.add_theme_constant_override("margin_bottom", 8)
	hm.add_child(head)
	card.add_child(hm)
	v.add_child(card)

	# Game-by-game strip (sudden death also lists its rounds).
	var strip := pages._row(10)
	strip.alignment = BoxContainer.ALIGNMENT_CENTER
	for g in r.games:
		var winner_team: Team = r.teams[g["winner"]]
		var p := UiKit.panel(winner_team.color.darkened(0.45), 10)
		Fx.reveal(p, 0.5 + 0.18 * float(g["number"] - 1))
		var col := pages._vbox(4)
		col.add_child(UiKit.label("GAME %d  -  %s" % [g["number"], MatchEngine.mode_name(g["mode"]).to_upper()], 13, UiKit.MUTED))
		col.add_child(UiKit.label("%s %s %s" % [m.away.abbrev, MatchResult.game_score_text(g, r.teams[0] != m.away), m.home.abbrev], 22, Color.WHITE))
		var sub := "%s win  -  %s" % [winner_team.abbrev, MatchEngine._fmt_secs(g["duration_s"])]
		if g["mode"] == MatchEngine.MODE_KOTH:
			sub = "%s win  -  hold time  -  %s" % [winner_team.abbrev, MatchEngine._fmt_secs(g["duration_s"])]
		col.add_child(UiKit.label(sub, 13, Color.WHITE))
		if not g["rounds"].is_empty():
			var rounds := pages._row(4)
			for rd in g["rounds"]:
				var rp := UiKit.panel(r.teams[rd["winner"]].color.darkened(0.2), 4)
				rp.add_child(UiKit.label("R%d %s" % [rd["number"], r.teams[rd["winner"]].abbrev], 12, Color.WHITE))
				rounds.add_child(rp)
			col.add_child(rounds)
		p.add_child(col)
		strip.add_child(p)
	v.add_child(strip)
	return v


func _summary_side(m: ScheduledMatch, t: Team, tag: String) -> Control:
	var col := pages._vbox(0)
	col.custom_minimum_size.x = 300
	var logo := UiKit.team_logo(t, 52)
	logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(logo)
	var won := m.winner() == t
	var n := UiKit.display(t.name.to_upper(), 24, Color.WHITE if won else Color(1, 1, 1, 0.6))
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(n)
	var rec := UiKit.label("%s   ·   %s" % [tag, pages._season().record_text(t)], 15, Color(1, 1, 1, 0.7))
	rec.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(rec)
	return col


## One team's players in the match (by impact, MVP marked) with their key stats; rows open the card.
func _box_pane(m: ScheduledMatch, t: Team, tag: String) -> Control:
	var r := m.result
	var ti := r.teams.find(t)
	var won := m.winner() == t
	var p := PanelContainer.new()
	var sb := UiKit.flat(UiKit.MINE if t.user_controlled else UiKit.PANEL, 4, 2, (UiKit.ACCENT.darkened(0.15) if t.user_controlled else UiKit.LINE))
	sb.border_width_top = 5
	sb.border_color = UiKit.accent_of(t) if not t.user_controlled else UiKit.ACCENT
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size.x = 650
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := pages._vbox(2)
	p.add_child(col)
	var head := pages._row(10)
	head.add_child(UiKit.team_logo(t, 32))
	var hv := pages._vbox(0)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_child(UiKit.display(t.name.to_upper(), 20, Color.WHITE))
	hv.add_child(UiKit.label("%s   -   %s" % [tag, "WIN" if won else "LOSS"], 13, UiKit.GOOD if won else UiKit.BAD))
	head.add_child(hv)
	var gw := UiKit.label(str(m.games_for(t)), 28, UiKit.GOOD if won else UiKit.MUTED)
	gw.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(gw)
	col.add_child(head)
	var hdr := pages._row(4)
	var pad := Control.new()
	pad.custom_minimum_size.x = 266
	hdr.add_child(pad)
	for c in FranchisePages._PANE_STATS:
		var hl := UiKit.label(c[0], 12, UiKit.MUTED)
		hl.custom_minimum_size.x = 50
		hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hdr.add_child(hl)
	col.add_child(hdr)
	# Every player who appeared (starters and substitutes), best impact first, in a scroll list of their own.
	var rows_box := pages._vbox(2)
	var scroll := ScrollContainer.new()
	scroll.name = "PlayersScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = minf(float(pages.box_rows(r, ti).size()), float(FranchisePages.BOX_VISIBLE_ROWS)) * 44.0
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows_box)
	rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	for pu: Dictionary in pages.box_rows(r, ti):
		var sid: int = pu["id"]
		var line: Dictionary = pu["line"]
		var so := pages._soldier(sid)
		var row := pages._row(4)
		if so != null:
			row.add_child(Portrait.new(so, 34, t.color, t))
		else:
			var gap := Control.new()
			gap.custom_minimum_size.x = 34
			row.add_child(gap)
		var nv := pages._vbox(0)
		nv.custom_minimum_size.x = 224
		nv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var nl := UiKit.label(so.tag() if so else "?", 17, UiKit.ACCENT if sid == r.mvp_id else Color.WHITE)
		nl.clip_text = true
		nv.add_child(nl)
		nv.add_child(UiKit.label("%s%s%s" % [line["slot"], "   -   SUB" if not pu["starter"] else "", "   -   MVP" if sid == r.mvp_id else ""], 12, UiKit.ACCENT if sid == r.mvp_id else UiKit.MUTED))
		row.add_child(nv)
		for c in FranchisePages._PANE_STATS:
			var key: String = c[1]
			var txt := ""
			match key:
				"hit":
					txt = "%d%%" % roundi(100.0 * line["hits"] / maxf(1.0, line["shots"]))
				"damage":
					txt = str(int(line["damage"]))
				"kd":
					txt = "%.2f" % (float(line.get("kills", 0)) / maxf(1.0, float(line.get("deaths", 0))))
				"hill_s":
					txt = MatchEngine._fmt_secs(line.get("hill_s", 0.0))
				_:
					txt = str(int(line.get(key, 0)))
			var sl := UiKit.label(txt, 16, Color.WHITE)
			sl.custom_minimum_size.x = 50
			sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			sl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			sl.size_flags_vertical = Control.SIZE_FILL
			row.add_child(sl)
		if so != null:
			var pick := so
			rows_box.add_child(_click_wrap(row, func(): pages.open_player(pick), 42))
		else:
			rows_box.add_child(row)
	return p


## The match event log, game by game.
func play_by_play(m: ScheduledMatch) -> Control:
	var r := m.result
	var v := pages._vbox(12)
	v.add_child(UiKit.label("%s  -  %s %d  -  %d %s" % [pages._season().week_label(m.week).to_upper(), m.away.name, m.games_for(m.away), m.games_for(m.home), m.home.name], 18, UiKit.MUTED))
	var pbp := RichTextLabel.new()
	pbp.bbcode_enabled = true
	pbp.fit_content = true
	pbp.focus_mode = Control.FOCUS_ALL
	pbp.add_theme_font_size_override("normal_font_size", 16)
	var psb := UiKit.flat(UiKit.PANEL, 8)
	psb.content_margin_left = 14
	psb.content_margin_right = 14
	psb.content_margin_top = 10
	psb.content_margin_bottom = 10
	pbp.add_theme_stylebox_override("normal", psb)
	pbp.add_theme_stylebox_override("focus", UiKit.flat(Color.TRANSPARENT, 8, 2, UiKit.ACCENT))
	var lines: Array[String] = []
	for e in r.events:
		var t := UiKit.esc(e)
		if e.begins_with("---") or e.begins_with("==="):
			t = "[color=white][b]%s[/b][/color]" % t
		elif e.contains("HEADSHOT"):
			t = "[color=#f59e0b]%s[/color]" % t
		lines.append(t)
	pbp.text = "\n".join(lines)
	v.add_child(pbp)
	return v
