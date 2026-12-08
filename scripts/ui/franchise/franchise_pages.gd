class_name FranchisePages
extends RefCounted
## Detail page builders for the franchise hub. Each returns a Control that the hub wraps in a
## titled, scrollable frame. Pages read Season state fresh every time they are built.

var hub: Control  # hub.gd; a Node, so no RefCounted cycle


func _season() -> Season:
	return hub.season


func _vbox(sep := 12) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


## Section label: short titles ("EAST DIVISION") in the broadcast face, long notes as muted text.
func _section(text: String) -> Label:
	if text.length() <= 40 and not text.contains("  -  "):
		return UiKit.display(text.to_upper(), 21, UiKit.TEXT)
	return UiKit.label(text, 15, UiKit.MUTED)


## Segmented toggle button: the active option is the slanted accent button.
func _seg(text: String, active: bool, cb: Callable, size := 16) -> Button:
	var b := UiKit.button(text, cb, size)
	if active:
		UiKit.style_primary(b)
	else:
		UiKit.style_skewed(b)
	return b


func _row(sep := 12) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


# --- standings / schedule / scores ------------------------------------------------

## "div" = one table per division, "league" = the whole league in one table.
var standings_view := "div"


func standings() -> Control:
	var s := _season()
	var v := _vbox()
	var field := s.playoff_field()
	var seeds := {}
	for i in field.size():
		seeds[field[i]] = i + 1
	var n_div := s.divisions().size()
	if s.has_divisions():
		var nav := _row()
		for o in [["div", "Divisions"], ["league", "Whole league"]]:
			var val: String = o[0]
			var b := _seg(o[1], standings_view == val, func():
				standings_view = val
				hub.replace("Standings", standings), 15)
			b.custom_minimum_size.x = 150
			nav.add_child(b)
		v.add_child(nav)
		v.add_child(_section("%d SEASON" % s.year))
		if standings_view == "div":
			for d in s.divisions():
				v.add_child(_section(d.to_upper() + " DIVISION"))
				v.add_child(_standings_table(s.division_standings(d), seeds, true))
		else:
			v.add_child(_standings_table(s.standings(), seeds, false))
	else:
		v.add_child(_section("%s  -  %d SEASON" % [Season.DIVISION_NAME.to_upper(), s.year]))
		v.add_child(_standings_table(s.standings(), seeds, false))
	return v


## One standings table. `div_rank`: number rows within the table instead of league rank.
func _standings_table(table_rows: Array, seeds: Dictionary, div_rank: bool) -> Control:
	var s := _season()
	var rows: Array = []
	var hl := {}
	var colors := {}
	var n_div := s.divisions().size() if s.has_divisions() else 0
	for i in table_rows.size():
		var r: StandingRow = table_rows[i]
		var seed := int(seeds.get(r.team, 0))
		var seed_text := "-"
		if seed > 0:
			seed_text = "%d%s" % [seed, (" DIV" if seed <= n_div else " WC") if n_div > 0 else ""]
		rows.append([i + 1 if div_rank else r.rank, r.team, r.wins, r.losses, "%.3f" % r.win_pct(),
			"%d-%d" % [r.div_wins, r.div_losses] if n_div > 0 else "-", r.games_won, r.games_lost,
			("%+d" % r.game_diff()), ("%+d" % r.point_diff()), r.streak, r.last5 if r.last5 != "" else "-", r.team.team_ovr(), seed_text])
		if r.team.user_controlled:
			hl[i] = UiKit.MINE
		colors[i] = {0: Color.WHITE if seed > 0 else UiKit.MUTED, 8: UiKit.GOOD if r.game_diff() > 0 else (UiKit.BAD if r.game_diff() < 0 else UiKit.TEXT),
			13: UiKit.ACCENT if seed > 0 and seed <= n_div else (UiKit.INFO if seed > 0 else UiKit.MUTED)}
	return UiKit.table(["#", "TEAM", "W", "L", "PCT", "DIV", "GW", "GL", "G DIFF", "PTS DIFF", "STRK", "LAST 5", "OVR", "SEED"], rows,
		[30, 250, 44, 44, 64, 56, 44, 44, 64, 76, 56, 80, 46, 70], hl, colors,
		func(i: int):
			var t: Team = (table_rows[i] as StandingRow).team
			hub.open(t.name, func(): return team_roster(t)))


func schedule() -> Control:
	var s := _season()
	var team := s.user_team()
	var v := _vbox()
	v.add_child(_section("%s  -  %d SCHEDULE" % [team.name.to_upper(), s.year]))
	var rows: Array = []
	var colors := {}
	var hl := {}
	var targets: Array = []
	for w in range(1, s.total_weeks() + 1):
		var m: ScheduledMatch = null
		for x in s.matches_for_week(w):
			if x.involves(team):
				m = x
		if m == null:
			if s.is_bye(team, w):
				rows.append([s.week_label(w), "BYE", "", "", ""])
				colors[rows.size() - 1] = {1: UiKit.MUTED}
				targets.append(null)
			continue
		var opp := m.opponent_of(team)
		var res := "-"
		if m.is_played():
			res = "%s %d-%d" % ["W" if m.winner() == team else "L", m.games_for(team), m.games_for(opp)]
			colors[rows.size()] = {4: UiKit.GOOD if m.winner() == team else UiKit.BAD}
		rows.append([s.week_label(w), ("vs " if m.home == team else "@ ") + opp.name, s.record_text(opp), opp.team_ovr(), res])
		if w == s.week:
			hl[rows.size() - 1] = UiKit.ACCENT.darkened(0.7)
		targets.append(m)
	v.add_child(UiKit.table(["WEEK", "OPPONENT", "OPP REC", "OPP OVR", "RESULT"], rows, [130, 300, 90, 90, 110], hl, colors,
		func(i: int):
			var m: ScheduledMatch = targets[i]
			if m == null:
				return
			if m.is_played():
				hub.open("Match Recap", func(): return recap(m))
			else:
				hub.open("Match Preview", func(): return preview(m))))
	return v


## The open page's own title (paging keeps it), or `fallback` when shown inline.
func _page_title(fallback: String) -> String:
	return hub.page_stack[-1]["title"] if not hub.page_stack.is_empty() else fallback


func scores(w: int) -> Control:
	var s := _season()
	w = clampi(w, 1, s.total_weeks())
	var v := _vbox()
	var nav := _row()
	var prev := UiKit.button("< Prev week", func(): hub.replace(_page_title("League Schedule"), func(): return scores(w - 1)))
	prev.disabled = w <= 1
	nav.add_child(prev)
	var lbl := UiKit.label(s.week_label(w).to_upper(), 24, Color.WHITE)
	lbl.custom_minimum_size.x = 220
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nav.add_child(lbl)
	var next := UiKit.button("Next week >", func(): hub.replace(_page_title("League Schedule"), func(): return scores(w + 1)))
	next.disabled = w >= s.total_weeks()
	nav.add_child(next)
	v.add_child(nav)

	var matches: Array = s.matches_for_week(w)
	if matches.is_empty():
		v.add_child(UiKit.label("Matchups not set yet - decided by earlier playoff results.", 16, UiKit.MUTED))
	for m in matches:
		v.add_child(_score_card(m))
	var byes: Array = s.bye_teams(w)
	if not byes.is_empty():
		v.add_child(UiKit.label("BYE: %s" % ", ".join(PackedStringArray(byes.map(func(t: Team): return t.name))), 15, UiKit.MUTED))
	return v


func _score_card(m: ScheduledMatch) -> Button:
	var s := _season()
	var body := ""
	for t in [m.away, m.home]:
		var won: bool = m.is_played() and m.winner() == t
		body += "%s[color=%s]%s  %s[/color]   [color=%s]%s[/color]\n" % [UiKit.logo_bb(t, 26),
			"white" if (won or not m.is_played()) else "#8b97ab", t.abbrev, UiKit.esc(t.name), UiKit.hex(UiKit.ACCENT),
			str(m.games_for(t)) if m.is_played() else s.record_text(t)]
	if m.is_played():
		var mvp := _soldier(m.result.mvp_id)
		body += "Final  -  %s  -  MVP %s" % [_games_brief(m.result), UiKit.esc(mvp.short_name()) if mvp else "-"]
	else:
		body += "Upcoming  -  %s" % m.stage
	var accent := m.home.color if not m.is_played() else m.winner().color
	return UiKit.tile("%s @ %s" % [m.away.abbrev, m.home.abbrev], body, Vector2(560, 160), accent,
		func():
			if m.is_played():
				hub.open("Match Recap", func(): return recap(m))
			else:
				hub.open("Match Preview", func(): return preview(m)))


## "TDM 50-41, KOTH 1:12-2:00, SD 4-2" (home side first).
func _games_brief(r: MatchResult) -> String:
	var parts: Array[String] = []
	for g in r.games:
		parts.append("%s %s" % [MatchEngine.MODE_SHORT[g["mode"]], MatchResult.game_score_text(g)])
	return ", ".join(parts)


func week_results(label: String, played: Array) -> Control:
	var s := _season()
	var v := _vbox()
	var team := s.user_team()
	var mine: ScheduledMatch = null
	for m in played:
		if m.involves(team):
			mine = m
	if mine:
		v.add_child(match_summary(mine, team))
		var wp := _row(16)
		wp.alignment = BoxContainer.ALIGNMENT_CENTER
		wp.add_child(_box_pane(mine, mine.away, "AWAY"))
		wp.add_child(_box_pane(mine, mine.home, "HOME"))
		v.add_child(wp)
		v.add_child(_pbp_button(mine))
	elif played.is_empty():
		v.add_child(FrontEnd.empty_note("Nothing to play."))
	else:
		v.add_child(UiKit.label("Bye week - your squad trained.", 22, Color.WHITE))
	if not s.last_injuries.is_empty():
		v.add_child(_section("INJURIES THIS WEEK"))
		for inj in s.last_injuries:
			var so: Soldier = inj["soldier"]
			var t: Team = inj["team"]
			v.add_child(UiKit.label("%s  %s  -  %s, out %d wk" % [t.abbrev, so.full_name(), inj["name"], inj["weeks"]],
				17, UiKit.BAD if t.user_controlled else UiKit.TEXT))
	if not played.is_empty():
		var potw := SeasonReview.player_of_week(s, (played[0] as ScheduledMatch).week)
		if not potw.is_empty():
			v.add_child(_potw_banner(potw, label))
	v.add_child(_section("AROUND THE LEAGUE  -  %s" % label.to_upper()))
	for m in played:
		v.add_child(_score_line(m))
	if s.champion and s.phase == Season.PHASE_OFFSEASON:
		v.add_child(UiKit.rich("[font_size=30][color=#f59e0b]%s are the %d champions![/color][/font_size]" % [UiKit.esc(s.champion.name), s.year], 18))
		var ret := s.retirements_in(s.year)
		if not ret.is_empty():
			v.add_child(UiKit.button("%d retirement%s announced - view" % [ret.size(), "" if ret.size() == 1 else "s"], hub.open_retirements, 15))
		v.add_child(UiKit.button("Re-sign your expiring players", hub.open_resign, 15))
	if not s.last_signings.is_empty():
		v.add_child(_section("FREE-AGENT SIGNINGS"))
		v.add_child(_signings_table(s.last_signings))
	return v


## One-line result: away logo/name, the series score, home name/logo, then the game scores.
## The user's match is tinted. Click for the recap (or the preview when unplayed).
func _score_line(m: ScheduledMatch) -> Button:
	var played := m.is_played()
	var row := _row(10)
	var side := func(t: Team, right: bool) -> Control:
		var won: bool = played and m.winner() == t
		var l := UiKit.label(t.name, 17, Color.WHITE if (won or not played) else UiKit.MUTED)
		l.custom_minimum_size.x = 230
		l.clip_text = true
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if right else HORIZONTAL_ALIGNMENT_RIGHT
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		return l
	row.add_child(UiKit.team_logo(m.away, 30))
	row.add_child(side.call(m.away, false))
	var mid := UiKit.label(("%d  -  %d" % [m.games_for(m.away), m.games_for(m.home)]) if played else "@", 20, UiKit.ACCENT)
	mid.custom_minimum_size.x = 80
	mid.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(mid)
	row.add_child(side.call(m.home, true))
	row.add_child(UiKit.team_logo(m.home, 30))
	var info := ""
	if played:
		var mvp := _soldier(m.result.mvp_id)
		info = "%s   -   MVP %s" % [_games_brief(m.result), mvp.short_name() if mvp else "-"]
	else:
		info = "%s  -  %s" % [_season().week_label(m.week), m.stage]
	var il := UiKit.label(info, 14, UiKit.MUTED)
	il.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	il.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(il)
	var b := _click_wrap(row, func():
		if m.is_played():
			hub.open("Match Recap", func(): return recap(m))
		else:
			hub.open("Match Preview", func(): return preview(m)), 42)
	b.custom_minimum_size.x = 1100
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var mine := m.involves(_season().user_team())
	b.add_theme_stylebox_override("normal", UiKit.flat(UiKit.MINE if mine else UiKit.PANEL, 6, 2 if mine else 0, UiKit.ACCENT.darkened(0.15)))
	return b


# --- match preview / recap -----------------------------------------------------------


## Pre-match screen for the user's fixture: both starting fives side by side, Watch or Sim.
func matchup(m: ScheduledMatch) -> Control:
	return hub.pages_match.matchup(m)


## Wraps `content` in a flat button (content ignores the mouse) so the whole row is clickable.
func _click_wrap(content: Control, cb: Callable, height: float) -> Button:
	return hub.pages_match._click_wrap(content, cb, height)


func _ignore_mouse(c: Control) -> void:
	hub.pages_match._ignore_mouse(c)


func preview(m: ScheduledMatch) -> Control:
	return hub.pages_match.preview(m)


## Full recap: the summary (score, games, both fives), play-by-play button, then full box scores.
var _recap_full := false


func recap(m: ScheduledMatch) -> Control:
	return hub.pages_match.recap(m)


func _pbp_button(m: ScheduledMatch) -> Button:
	return hub.pages_match._pbp_button(m)


## Score header (series score, game-by-game strip) over the two starting fives side by side,
## away on the left and home on the right. `persp` (the user's team) adds VICTORY / DEFEAT.
func match_summary(m: ScheduledMatch, persp: Team = null) -> Control:
	return hub.pages_match.match_summary(m, persp)


const _PANE_STATS := [["K", "kills"], ["D", "deaths"], ["K/D", "kd"], ["A", "assists"], ["DMG", "damage"], ["HIT%", "hit"], ["HS", "headshots"], ["HILL", "hill_s"]]

## One team's players in the match (by impact, MVP marked) with their key stats; rows open the card.
func _box_pane(m: ScheduledMatch, t: Team, tag: String) -> Control:
	return hub.pages_match._box_pane(m, t, tag)


## Rows of a team's post-game list: every player who appeared (r.players_used), ranked by impact (r.top_performers).
## Each {id, soldier, slot, starter, games, minutes, impact, line}.
static func box_rows(r: MatchResult, ti: int) -> Array[Dictionary]:
	return r.top_performers(ti, 1000)


## Rows shown before the post-game list scrolls.
const BOX_VISIBLE_ROWS := 8


# --- team pages --------------------------------------------------------------------

func roster() -> Control:
	return hub.pages_roster.roster()


# --- green team --------------------------------------------------------------------

## Team > Green Team: the development roster (roster-style table) with Call Up buttons, the
## injured list's replacement options and active injury replacements.
func green_team() -> Control:
	return hub.pages_roster.green_team()


## "Call up X?" with what it means: his deal now, the end-of-season negotiation and his send-down.
func confirm_call_up(so: Soldier, after: Callable) -> void:
	hub.pages_roster.confirm_call_up(so, after)


## "Send down X?": uses his one send-down; he keeps any call-up negotiation.
func confirm_send_down(so: Soldier, after: Callable) -> void:
	hub.pages_roster.confirm_send_down(so, after)


## "Sign X to the Green Team?": a free agent joins on a Green Team deal at once (offseason only).
func confirm_green_sign(so: Soldier, after: Callable) -> void:
	hub.pages_roster.confirm_green_sign(so, after)


## Turn an injury replacement into a full call-up.
func confirm_convert(so: Soldier, after: Callable) -> void:
	hub.pages_roster.confirm_convert(so, after)


## Player Progression: players who can afford an upgrade on the left; the selected
## one on the right with his stat groups as 0-99 cap bars. Click a group to spend SP on it.
var _prog_sel_id := -1


func progression() -> Control:
	return hub.pages_roster.progression()


## Column sort per table mode: mode -> [key, descending].
var _sort := {}
## Player tables open sorted by OVR, best first.
const DEFAULT_SORT := {&"roster": [&"ovr", true], &"green": [&"ovr", true], &"fa": [&"ovr", true], &"contracts": [&"ovr", true], &"drill": [&"ovr", true],
	&"team_stats": [&"kills", true], &"league_stats": [&"kills", true], &"prospects": [&"proj", true], &"league_teams": [&"w", true]}


func _sort_state(mode: StringName) -> Array:
	return hub.pages_roster._sort_state(mode)


func _set_sort(mode: StringName, key: StringName) -> void:
	hub.pages_roster._set_sort(mode, key)


func _sort_value(s: Soldier, key: StringName, team: Team) -> Variant:
	return hub.pages_roster._sort_value(s, key, team)


func _sorted(list: Array, mode: StringName, team: Team) -> Array:
	return hub.pages_roster._sorted(list, mode, team)


## A sortable header row: one flat button per column; the active column shows an arrow.
## `cols` entries are [title, min width, sort key (optional), stretch ratio (optional: the column then fills spare width)].
## `right_pad` leaves room on the right for controls the rows have after the columns.
func _sort_header(mode: StringName, cols: Array, rebuild: Callable, right_pad := 0) -> Control:
	return hub.pages_roster._sort_header(mode, cols, rebuild, right_pad)


func _roster_table(team: Team = null, rebuild := Callable()) -> Control:
	return hub.pages_roster._roster_table(team, rebuild)


## Roster table columns: [header, width, sort key]. Rows carry name (with position underneath),
## age, potential + dev stars, OVR (with the morale effect), one column per stat group, then per mode:
## roster = morale + lineup slot / status; fa = asking price + offers.
const RCOL_NAME := 210
const RCOL_AGE := 44
const RCOL_POT := 64
const RCOL_OVR := 84
const RCOL_GROUP := 96
const RCOL_GROUP_NARROW := 76  # Green Team table: leaves room for the Call Up button
const RCOL_MORALE := 70
const RCOL_STATUS := 150
const RCOL_CONTRACT := 110
const RCOL_OFFERS := 150
const RCOL_REPS := 80
const RCOL_DOWN := 80


func _roster_cols(mode: StringName) -> Array:
	return hub.pages_roster._roster_cols(mode)


## OVR shown in roster rows: at his lineup slot, else at his best position.
func _row_ovr(team: Team, s: Soldier) -> int:
	return hub.pages_roster._row_ovr(team, s)


func _row_role(team: Team, s: Soldier) -> Scheme.Role:
	return hub.pages_roster._row_role(team, s)


## "69 (-4)": a rating plus the morale effect on it (green boost, red penalty).
static func delta_bb(delta: int, size := 14) -> String:
	if delta == 0:
		return ""
	return " [font_size=%d][color=%s](%s%d)[/color][/font_size]" % [size, UiKit.hex(UiKit.GOOD if delta > 0 else UiKit.BAD), "+" if delta > 0 else "", delta]


func _ovr_cell(value: int, delta: int, width: int, size := 24) -> Control:
	return hub.pages_roster._ovr_cell(value, delta, width, size)


static func morale_color(m: float) -> Color:
	if m >= Soldier.MORALE_BOOST_START:
		return UiKit.GOOD
	if m >= Soldier.MORALE_NEUTRAL:
		return UiKit.INFO
	if m >= 60.0:
		return Color("#f97316")
	return UiKit.BAD


## One soldier row. `team` is null for free agents (mode "fa"), which open the offer page.
## Hovering or focusing a row shows that soldier in the pane above the table.
func _roster_row(team: Team, s: Soldier, mode: StringName, pane: Control = null) -> Control:
	return hub.pages_roster._roster_row(team, s, mode, pane)


## The big "selected player" pane over roster-style tables (Madden / 2K roster screen).
func _player_pane() -> PanelContainer:
	return hub.pages_roster._player_pane()


func _fill_pane(pane: Control, s: Soldier, team: Team) -> void:
	hub.pages_roster._fill_pane(pane, s, team)


func _fact_box(title: String, value_bb: String, boxed := true) -> Control:
	return hub.pages_roster._fact_box(title, value_bb, boxed)


func _ring_block(title: String, value: float, max_value: float, color: Color, text: String, sub: String, diameter := 84) -> Control:
	return hub.pages_roster._ring_block(title, value, max_value, color, text, sub, diameter)


func _big_cell(text: String, color: Color, width: int, size := 24) -> Control:
	return hub.pages_roster._big_cell(text, color, width, size)


## A group rating: the number over a thin bar filled to the rating, both in the rating color.
func _rating_cell(value: int, width: int) -> Control:
	return hub.pages_roster._rating_cell(value, width)


## Potential grades share the scouting grade colors: F red .. A green.
static func potential_color(grade: int) -> Color:
	return TIER_COLORS[clampi(grade, 0, TIER_COLORS.size() - 1)]


## His Potential as the club knows it (see Soldier.potential_text): the grade color once reps reveal it.
static func pot_color(s: Soldier) -> Color:
	return potential_color(s.potential_grade()) if s.potential_known() else UiKit.MUTED


## His Potential letter (or scouted range) in its grade color (BBCode).
static func pot_bb(s: Soldier) -> String:
	return "[color=%s]%s[/color]" % [UiKit.hex(pot_color(s)), s.potential_text()]


## Potential letter plus dev stars as text (BBCode), where the insignia graphic doesn't fit.
static func pot_dev_bb(s: Soldier, star_font := 0) -> String:
	var stars := s.dev_text() if star_font <= 0 else "[font_size=%d]%s[/font_size]" % [star_font, s.dev_text()]
	return "%s [color=%s]%s[/color]" % [pot_bb(s), UiKit.hex(DevInsignia.GOLD), stars]


## Plain "B ★★★" for text tables.
static func pot_dev_text(s: Soldier) -> String:
	return "%s %s" % [s.potential_text(), s.dev_text()]


## Table cell: the Potential letter with the dev-star insignia beside it.
func _pot_cell(s: Soldier, width: int, size := 24, star := 9.0) -> Control:
	return hub.pages_roster._pot_cell(s, width, size, star)


func _potential_legend() -> Control:
	return hub.pages_roster._potential_legend()


func _slot_order(team: Team, s: Soldier) -> int:
	return hub.pages_roster._slot_order(team, s)


## Short slot label for list rows: the lineup slot, "BN" on the bench, "GT" on the Green Team.
func _slot_tag(team: Team, s: Soldier) -> String:
	return hub.pages_roster._slot_tag(team, s)


## Player page tabs (Madden player card): Overview, Ratings, Contract, Stats, Personality.
const PLAYER_TABS := ["Overview", "Ratings", "Contract", "Stats", "Personality", "Progression"]
var _player_tab := 0
## Stats tab view: true = this season match by match, false = career by season.
var _stats_season := true
var _stats_phase := StatRegistry.PHASE_COMBINED


func open_player(s: Soldier, tab := 0) -> void:
	hub.pages_player_detail.open_player(s, tab)


func player(s: Soldier) -> Control:
	return hub.pages_player_detail.player(s)


const PLAYER_STORIES := 6


## A _fact_box holding any control (e.g. the dev insignia) instead of text.
func _fact_box_ctrl(title: String, ctrl: Control, boxed := true) -> Control:
	return hub.pages_player_detail._fact_box_ctrl(title, ctrl, boxed)


## Tier colours for ability cards: locked, bronze, silver, gold.
const ABILITY_TIER_COLORS := [Color("#6b7280"), Color("#cd7f32"), Color("#c3ccd8"), Color("#f5c542")]


var _an_season := true
var _an_phase := StatRegistry.PHASE_COMBINED


func _dna_color(v: float) -> Color:
	return hub.pages_player_detail._dna_color(v)


## A labelled bar: "LABEL  [=====-----]  detail".
func _meter(label: String, value: float, max_value: float, color: Color, detail: String, label_w := 76, font := 15) -> Control:
	return hub.pages_player_detail._meter(label, value, max_value, color, detail, label_w, font)


## Lineup: the scheme drawn as a formation (front = top, card spots from Scheme.LAYOUTS).
## Click a slot then a bench card (or another slot) to swap; or pick a bench card first, then a slot.
## The scheme list previews each formation (with its best lineup) on hover and applies it on click.
const CARD := Vector2(170, 214)
var _lineup_slot: StringName = &""
var _lineup_bench: Soldier
var _scheme_open := false


func lineup() -> Control:
	return hub.pages_lineup.lineup()


## Weekly Training: every soldier's intensity as a four-way strip that shows what each choice costs and
## pays (XP, fatigue, injury risk), grouped into starters / bench / Green Team under a team-wide summary.
## Nothing is rebuilt on a pick: the row and the summary update in place and animate the change.
func training() -> Control:
	var season := _season()
	var team := season.user_team()
	var ctx := {
		"team": team,
		"plays": season.team_plays_this_week(team),
		"starters": team.starters(),
		"rows": [],
		"tiles": {},
	}
	var v := _vbox(8)
	v.add_child(_training_summary(ctx))

	var top := _row()
	top.add_child(UiKit.button("Auto-Set intensities", func():
		Training.ai_set_intensities(team)
		_training_refresh_all(ctx)))
	top.add_child(UiKit.button("All Normal", func():
		for so in team.org():
			so.intensity = Soldier.INTENSITY_NORMAL
		_training_refresh_all(ctx)))
	var rest_btn := UiKit.button("Rest advised", func():
		for r in ctx["rows"]:
			if r["advised"] and not r["s"].is_injured():
				r["s"].intensity = Soldier.INTENSITY_REST
		_training_refresh_all(ctx))
	ctx["rest_btn"] = rest_btn
	top.add_child(rest_btn)
	# Blanket-set everyone (healthy) to one chosen intensity: picking it from the list applies it at once.
	var set_lbl := UiKit.label("Set everyone to:", 16, UiKit.MUTED)
	set_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(set_lbl)
	var set_pick := OptionButton.new()
	set_pick.custom_minimum_size = Vector2(130, 44)
	UiKit.style_button(set_pick)
	set_pick.add_item("Choose...")
	set_pick.set_item_disabled(0, true)
	for it in Training.INTENSITIES:
		set_pick.add_item(Training.label(it))
	set_pick.select(0)
	set_pick.item_selected.connect(func(idx: int):
		if idx < 1:
			return
		var chosen: StringName = Training.INTENSITIES[idx - 1]
		for so in team.org():
			if not so.is_injured():
				so.intensity = chosen
		_training_refresh_all(ctx)
		set_pick.select(0))
	top.add_child(set_pick)
	v.add_child(top)

	var by_slot := func(a: Soldier, b: Soldier): return _slot_order(team, a) < _slot_order(team, b)
	var starters: Array = team.roster.filter(func(x: Soldier): return ctx["starters"].has(x))
	var bench: Array = team.roster.filter(func(x: Soldier): return not ctx["starters"].has(x))
	starters.sort_custom(by_slot)
	bench.sort_custom(by_slot)
	var n := 0
	for g in [["Starters", starters], ["Bench", bench], ["Green Team", team.green_team.duplicate()]]:
		var list: Array = g[1]
		if list.is_empty():
			continue
		var head := _row(14)
		head.add_child(UiKit.heading(g[0], 22))
		var cnt := UiKit.label("%d soldiers" % list.size(), 15, UiKit.MUTED)
		cnt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(cnt)
		v.add_child(head)
		for so: Soldier in list:
			v.add_child(_training_row(ctx, so, minf(0.6, 0.03 * n)))
			n += 1

	if not season.can_train_user_team():
		pass  # (the "training starts in Week 1" note is stashed in HelpText)
	elif season.user_trained():
		UiKit.dock_footer(v, UiKit.nav_footer(UiKit.action_button("View Results", func(): hub.open("Training Results", training_results, true), 18)))
	else:
		var go := UiKit.action_button("Confirm & Train", func():
			season.train_user_team()
			hub.replace("Training Results", training_results, true), 18)
		UiKit.dock_footer(v, UiKit.nav_footer(go))
	_training_refresh_all(ctx, true)
	return v


static func _risk_color(p: float) -> Color:
	if p < 0.02:
		return UiKit.GOOD
	if p < 0.04:
		return Color("#eab308")
	return UiKit.BAD


func _training_row(ctx: Dictionary, s: Soldier, delay: float) -> Control:
	return hub.pages_training._training_row(ctx, s, delay)


func _training_refresh_all(ctx: Dictionary, initial := false) -> void:
	hub.pages_training._training_refresh_all(ctx, initial)


## The team-wide summary tiles above the list.
func _training_summary(ctx: Dictionary) -> Control:
	return hub.pages_training._training_summary(ctx)


## The user's weekly training results: XP gained, the new XP bar and any skill points earned.
func training_results() -> Control:
	return hub.pages_training.training_results()


var _training_fx_key := ""
## Player page: the group just upgraded {sid, group, before (stat -> old rating), old_rating}; consumed by the rebuild.
var _stat_fx := {}


func injuries() -> Control:
	return hub.pages_training.injuries()


func _status_text(s: Soldier) -> String:
	return hub.pages_training._status_text(s)


static func fatigue_color(f: float) -> Color:
	if f < 50.0:
		return UiKit.GOOD
	if f < 75.0:
		return Color("#eab308")
	return UiKit.BAD


func team_stats() -> Control:
	return hub.pages_training.team_stats()


## Every soldier who has played this season, any team.
func league_stats() -> Control:
	return hub.pages_training.league_stats()


static func _stat_value(t: Dictionary, key: StringName) -> Variant:
	match key:
		&"name":
			var s: Soldier = t["soldier"]
			return s.last_name + " " + s.first_name
		&"team": return (t["team"] as Team).abbrev if t["team"] != null else ""
		&"role": return Scheme.ROLE_NAMES[Scheme.best_role((t["soldier"] as Soldier).stats)]
		&"kd": return float(t["kills"]) / maxi(1, int(t["deaths"]))
		&"hit": return float(t["hits"]) / maxi(1, int(t["shots"]))
		&"hs": return float(t["headshots"]) / maxi(1, int(t["hits"]))
	return t.get(String(key), 0)


# --- league pages ------------------------------------------------------------------

func playoffs() -> Control:
	return hub.pages_league_view.playoffs()


## The bracket with logos: projected from today's standings in the regular season, the real
## series once the playoffs start. compact = the Home pane version.
func bracket_view(compact: bool) -> Control:
	return hub.pages_league_view.bracket_view(compact)


## Per-team season totals (regular season and playoffs): team -> {gp, w, l, kills, deaths, ...}.
func team_aggregates() -> Dictionary:
	return hub.pages_league_view.team_aggregates()


## League-wide team stats this season (regular season and playoffs), sortable.
func league_team_stats() -> Control:
	return hub.pages_league_view.league_team_stats()


func team_rankings() -> Control:
	return hub.pages_league_view.team_rankings()


func news() -> Control:
	return hub.pages_league_view.news()


## Save (saving = true) or load page: the autosave plus the manual slots.
func save_load(saving: bool) -> Control:
	return hub.pages_league_view.save_load(saving)


## One slot tile; shared by the hub page and the title screen's load menu.
static func save_slot_tile(slot: int, saving: bool, app: Node, refresh: Callable) -> Control:
	var info := SaveSystem.slot_info(slot)
	var name := "AUTOSAVE" if slot == SaveSystem.AUTO_SLOT else "SLOT %d" % slot
	var body := "[color=#8b97ab]Empty[/color]"
	if not info.is_empty():
		body = "[color=white]%s[/color]   %s season  -  %s\n[color=#8b97ab]saved %s[/color]" % [UiKit.esc(String(info.get("team", "?"))),
			str(info.get("year", "?")), String(info.get("week", "")), String(info.get("saved_at", "")).replace("T", " ")]
	var cb := func():
		if saving:
			var err := SaveSystem.save(app.season, slot, name)
			app.toast("Saved to %s." % name.to_lower() if err == "" else err)
			refresh.call()
		elif info.is_empty():
			app.toast("That slot is empty.")
		else:
			app.load_franchise(slot)
	var t := UiKit.tile(name, body, Vector2(720, 96), UiKit.ACCENT if not info.is_empty() else UiKit.MUTED, cb)
	if saving or not info.is_empty():
		return t
	t.disabled = true
	return t


## One league-wire story (LeagueNews item).
## One league-wire story. With `link`, clicking it opens the page of the soldier it is about.
func _wire_panel(n: Dictionary, link := true) -> Control:
	return hub.pages_league_view._wire_panel(n, link)


## Starter promises judged and talks that broke down, newest season first (BBCode).
func _relations_news() -> Array[String]:
	return hub.pages_league_view._relations_news()


## Most recent first. Generated from match results.
func headlines(limit: int) -> Array[String]:
	return hub.pages_league_view.headlines(limit)


## Gold banner for the week's best performer; clicking opens his player card.
func _potw_banner(p: Dictionary, week_text: String) -> Control:
	return hub.pages_league_view._potw_banner(p, week_text)


func sim_options() -> Control:
	return hub.pages_league_view.sim_options()


func coming_soon(title: String, bullets: Array) -> Control:
	return hub.pages_league_view.coming_soon(title, bullets)


# --- scouting & draft --------------------------------------------------------------

const TIER_COLORS := [Color("#ef4444"), Color("#f97316"), Color("#e5e7eb"), Color("#38bdf8"), Color("#22c55e")]

## Position filter shared by the scouting list and the draft room (-1 = all).
var role_filter := -1


func _filter_row(title: String, rebuild: Callable) -> HBoxContainer:
	return hub.pages_scout_draft._filter_row(title, rebuild)


## Scouting-only filters: home region ("" = all) and favorites only.
var region_filter := ""
var favorites_only := false


const AREA_COLORS := {"A": Color("#22c55e"), "B+": Color("#38bdf8"), "B": Color("#38bdf8"), "C+": Color("#e5e7eb"), "C": Color("#e5e7eb"),
	"D": Color("#f97316"), "F": Color("#ef4444")}


## Prospect table layout (shared by Scouting and the Draft Room): portrait, name/age/pos,
## projection, one column per stat group, then the action button. The name and group
## columns stretch to fill the window; the rest are fixed.
const PCOL_PORTRAIT := 38
const PCOL_NAME := 210
const PCOL_PROJ := 112
const PCOL_AREA := 66
const PCOL_GROUP := 130
const PCOL_ACTION := 96
const PCOL_STAR := 44
const PCOL_SEP := 10
## Space after the stretching columns: the row's right padding, then separator, action, separator, star.
const PCOL_TRAIL := 14 + PCOL_SEP + PCOL_ACTION + PCOL_SEP + PCOL_STAR
const PCOL_NAME_STRETCH := 1.4
const PCOL_GROUP_STRETCH := 1.0


const TIER_WORDS := ["Poor", "Below avg", "Average", "Good", "Elite"]


func _two_lines(top: String, top_color: Color, bottom: String, width: int, top_size := 16, bottom_color := UiKit.MUTED, stretch := 0.0) -> Control:
	return hub.pages_scout_draft._two_lines(top, top_color, bottom, width, top_size, bottom_color, stretch)


var _scout_help_open := false


func _scout_help() -> Control:
	return hub.pages_scout_draft._scout_help()


func scouting() -> Control:
	return hub.pages_scout_draft.scouting()


## The scouting report on one prospect: who he is, a tier bar per stat group and the notes each scout point earned.
func prospect(p: Prospect) -> Control:
	return hub.pages_scout_draft.prospect(p)


const NOTE_COLORS := {2: Color("#22c55e"), 1: Color("#38bdf8"), 0: Color("#8b97ab"), -1: Color("#f97316"), -2: Color("#ef4444")}
const NOTE_ICONS := {2: "▲▲", 1: "▲", 0: "•", -1: "▼", -2: "▼▼"}


## Draft clock: USER_PICK_SECONDS on your pick (then the best available is auto-picked), CPU
## teams pick after CPU_PICK_SECONDS. The clock only runs while the Draft Room is open.
const USER_PICK_SECONDS := 120.0
const CPU_PICK_SECONDS := 5.0
var _clock_pick := -1
var _clock_left := 0.0
var _draft_paused := false


static func clock_text(seconds: float) -> String:
	var whole := ceili(maxf(seconds, 0.0))
	return "%d:%02d" % [whole / 60, whole % 60]


func draft_room() -> Control:
	return hub.pages_scout_draft.draft_room()


func mock_draft() -> Control:
	return hub.pages_scout_draft.mock_draft()


## One prospect news story. With `clickable`, the panel opens the prospect.
func _story_panel(n: Dictionary, clickable: bool, compact := false) -> Control:
	return hub.pages_scout_draft._story_panel(n, clickable, compact)


const RECAP_GROUP_ABBREV := {Stats.ACCURACY: "ACC", Stats.HANDLING: "HND", Stats.PHYSICALITY: "PHY", Stats.MENTALITY: "MEN", Stats.OBJECTIVE: "OBJ", Stats.DURABILITY: "DUR"}


## Draft recap: every pick with ratings and potential revealed, plus each prospect's hidden
## archetype (phenom, blue chip, specialist) and steals/reaches versus his real value.
func draft_recap(d: Draft) -> Control:
	return hub.pages_scout_draft.draft_recap(d)


# --- training camp -----------------------------------------------------------------

## Which tab the camp page shows: &"" = automatic (the plan until it is confirmed, then the report), else &"plan"/&"report".
var _camp_tab: StringName = &""
var _camp_scroll := 0
var _camp_scroll_node: ScrollContainer = null


func _camp_refresh() -> void:
	hub.pages_camp._camp_refresh()


func _camp_text_btn(text: String, cb: Callable, size := 16) -> Button:
	return hub.pages_camp._camp_text_btn(text, cb, size)


func _camp_heading(text: String, width: int) -> Control:
	return hub.pages_camp._camp_heading(text, width)


func _camp_chip(text: String, accent := Color.WHITE) -> Control:
	return hub.pages_camp._camp_chip(text, accent)


func training_camp() -> Control:
	return hub.pages_camp.training_camp()


## "Run camp?" summary: how many players per group, the points to expect, and a sample of the plan.
func _camp_confirm_card(s: Season) -> Control:
	return hub.pages_camp._camp_confirm_card(s)


## The gold spotlight for a player whose dev stars rose (the scrimmage standout). `res` may carry "quote" and "standout".
func _camp_breakout_card(res: Dictionary, big := false) -> Control:
	return hub.pages_camp._camp_breakout_card(res, big)


## One player's camp: points, stat bars, the breakout card if he earned one, and how the points were worked out.
func camp_result(so: Soldier) -> Control:
	return hub.pages_camp.camp_result(so)


# --- offseason scrimmage ------------------------------------------------------------

## The two fives being built (soldier ids, in the order they were placed), and which camp they belong to.
var _scr_blue: Array = []
var _scr_red: Array = []
var _scr_camp_id := 0
## The empty slot picked on a team card (0 = Blue, 1 = Red, -1 = none): the next player clicked in the pool goes there.
var _scr_target := -1


func _scr_set(blue: Array, red: Array) -> void:
	hub.pages_scrimmage._scr_set(blue, red)


func _scr_balance(s: Season) -> void:
	hub.pages_scrimmage._scr_balance(s)


func _scr_header(s: Season) -> Control:
	return hub.pages_scrimmage._scr_header(s)


func _scr_tab(s: Season) -> Control:
	return hub.pages_scrimmage._scr_tab(s)


## The scrimmage's result page: score, MVP, the breakout card, XP per player with OVR/POT/dev and the Green Team bonus.
func scrimmage_result() -> Control:
	return hub.pages_scrimmage.scrimmage_result()


func _commas(n: int) -> String:
	return hub.pages_scrimmage._commas(n)


func _confirm_modal(content: Control, confirm_text: String, on_confirm: Callable) -> Control:
	return hub.pages_scrimmage._confirm_modal(content, confirm_text, on_confirm)


## What the drill did: each stat before -> after.

# --- awards / development ----------------------------------------------------------

func awards() -> Control:
	var s := _season()
	var v := _vbox(14)
	var latest: SeasonReview = s.review_history[-1] if not s.review_history.is_empty() else null
	if s.review == null:
		v.add_child(_section("%d AWARD RACE" % s.year))
		v.add_child(_award_race())
	if latest != null:
		v.add_child(_section("%d AWARDS" % latest.year))
		var rows: Array = []
		var targets: Array = []
		for a in latest.awards:
			rows.append([a["award"], a["soldier"].full_name(), a["team"].abbrev if a["team"] != null else "-", a["line"]])
			targets.append(a["soldier"])
		var award_table := _soldier_table(["AWARD", "SOLDIER", "TEAM", "SEASON"], rows, [200, 220, 70, 330], targets)
		v.add_child(award_table)
		# The MVP row (first) gets a gold wash the first time the awards are shown this season.
		if award_table.get_child_count() > 1 and Fx.memo("awards_shown", latest.year) != latest.year:
			Fx.wash(award_table.get_child(1), Color("#eab308", 0.4), 1.6, 0.5)
		v.add_child(_section("%d ALL-LEAGUE TEAM" % latest.year))
		rows = []
		targets = []
		for a in latest.all_league:
			rows.append([Scheme.ROLE_NAMES[a["role"]], a["soldier"].full_name(), a["team"].abbrev if a["team"] != null else "-", a["line"]])
			targets.append(a["soldier"])
		v.add_child(_soldier_table(["POS", "SOLDIER", "TEAM", "SEASON"], rows, [200, 220, 70, 330], targets))
		v.add_child(_section("%d DEV STAR CHANGES" % latest.year))
		rows = []
		targets = []
		var colors := {}
		for c in latest.dev_changes:
			var so: Soldier = c["soldier"]
			colors[rows.size()] = {3: UiKit.MUTED, 4: UiKit.GOOD if int(c["to"]) > int(c["from"]) else UiKit.BAD}
			rows.append([so.full_name(), c["team"].abbrev if c["team"] != null else "-", so.age,
				Soldier.dev_stars(c["from"]), Soldier.dev_stars(c["to"]), ", ".join(c["reasons"])])
			targets.append(so)
		if rows.is_empty():
			v.add_child(FrontEnd.empty_note("No changes."))
		else:
			var dev_table := _soldier_table(["SOLDIER", "TEAM", "AGE", "FROM", "TO", "WHY"], rows, [220, 70, 50, 70, 70, 400], targets, colors)
			v.add_child(dev_table)
			# Stars gained wash green, stars lost wash red, one after another down the list.
			var dev_i := 0
			for c in latest.dev_changes:
				if dev_i >= 12 or dev_i + 1 >= dev_table.get_child_count():
					break
				Fx.wash(dev_table.get_child(dev_i + 1), Color(UiKit.GOOD if int(c["to"]) > int(c["from"]) else UiKit.BAD, 0.3), 1.0, 0.6 + 0.12 * dev_i)
				dev_i += 1
	if not s.aging_report.is_empty():
		v.add_child(_section("AGING"))
		var rows: Array = []
		var targets: Array = []
		for r in s.aging_report:
			var so: Soldier = r["soldier"]
			var parts: PackedStringArray = []
			for g in r["changes"]:
				parts.append("%s %d" % [Stats.GROUP_LABELS[g], r["changes"][g]])
			rows.append([so.full_name(), r["team"].abbrev, r["age"], ", ".join(parts)])
			targets.append(so)
		v.add_child(_soldier_table(["SOLDIER", "TEAM", "AGE", "DECLINE"], rows, [220, 70, 50, 480], targets))
	if s.review_history.size() > 1:
		v.add_child(_section("PAST MVPs"))
		var rows: Array = []
		var targets: Array = []
		for i in range(s.review_history.size() - 1, -1, -1):
			var rev: SeasonReview = s.review_history[i]
			if rev.awards.is_empty():
				continue
			rows.append([rev.year, rev.awards[0]["soldier"].full_name(), rev.awards[0]["line"]])
			targets.append(rev.awards[0]["soldier"])
		v.add_child(_soldier_table(["YEAR", "MVP", "SEASON"], rows, [70, 220, 330], targets))
	return v


func _award_race() -> Control:
	var all := season_totals()
	var most := 0
	for t in all:
		most = maxi(most, t["matches"])
	var rows := all.filter(func(t): return t["matches"] >= maxi(1, ceili(most / 2.0)))
	rows.sort_custom(func(a, b): return a["impact"] / a["matches"] > b["impact"] / b["matches"])
	rows = rows.slice(0, 8)
	if rows.is_empty():
		return UiKit.label("No matches played yet.", 15, UiKit.MUTED)
	var cells: Array = []
	var targets: Array = []
	for i in rows.size():
		var t: Dictionary = rows[i]
		cells.append([i + 1, t["soldier"].full_name(), t["team"].abbrev, Scheme.ROLE_NAMES[t["role"]] if t["role"] >= 0 else "-",
			t["matches"], t["kills"], "%.0f" % (t["impact"] / t["matches"])])
		targets.append(t["soldier"])
	return _soldier_table(["#", "SOLDIER", "TEAM", "POS", "GP", "K", "IMP/G"], cells, [40, 220, 70, 110, 50, 50, 80], targets)


func _soldier_table(headers: Array, rows: Array, widths: Array, targets: Array, colors := {}) -> Control:
	var hl := {}
	for i in targets.size():
		var team := _team_of(targets[i])
		if team != null and team.user_controlled:
			hl[i] = UiKit.MINE
	return UiKit.table(headers, rows, widths, hl, colors, func(i: int):
		var so: Soldier = targets[i]
		open_player(so))


# --- league players: teams, free agency, contracts, retirements -----------------------

func teams() -> Control:
	return hub.pages_league_players.teams()


func team_roster(t: Team) -> Control:
	return hub.pages_league_players.team_roster(t)


var fa_role_filter := -1


func free_agents() -> Control:
	return hub.pages_league_players.free_agents()


## Offer builder state (salary in $K, years) for the soldier on the offer page.
var _offer_soldier: Soldier
var _offer_salary := 0
var _offer_years := 1
var _offer_promise := false
var _offer_bonus := 0


func open_offer(s: Soldier) -> void:
	hub.pages_league_players.open_offer(s)


func offer() -> Control:
	return hub.pages_league_players.offer()


var _confirm_release: Soldier


func contracts() -> Control:
	return hub.pages_league_players.contracts()


const CONTRACT_COLS := [["SOLDIER", 240, &"name"], ["AGE", 50, &"age"], ["OVR", 60, &"ovr"], ["POSITION", 110, &"role"],
	["SALARY", 100, &"salary"], ["YEARS LEFT", 100, &"years"], ["REMAINING", 110, &"total"], ["DEAD $ IF CUT", 120, &"dead"],
	["MORALE", 80, &"morale"], ["SLOT", 110, &"slot"]]


var _resign_years := {}


func resign() -> Control:
	return hub.pages_league_players.resign()


## "$4.20M x 3 + $1.00M bonus + NTC" for an agreed extension.
func _ext_text(so: Soldier) -> String:
	return hub.pages_league_players._ext_text(so)


## In-season extensions: the user's players in their last contract year, their ask and where
## talks stand.
func extensions() -> Control:
	return hub.pages_league_players.extensions()


## Negotiation room state.
var _neg_soldier: Soldier
var _neg_salary := 0
var _neg_years := 1
var _neg_bonus := 0
var _neg_ntc := false
var _neg_promise := false
var _neg_keep := false
## The pitch (argument id) riding on the next offer; &"" = none.
var _neg_pitch: StringName = &""
var _neg_tab: StringName = Negotiation.SELL


func open_negotiation(s: Soldier, years := 0) -> void:
	hub.pages_league_players.open_negotiation(s, years)


func negotiate() -> Control:
	return hub.pages_league_players.negotiate()


static func _pct(c: float) -> String:
	return "%d%%" % (roundi(c * 100.0) if c >= 1.0 else mini(roundi(c * 100.0), 99))


static func _chance_color(c: float) -> Color:
	if c >= 0.7:
		return UiKit.GOOD
	if c >= 0.4:
		return UiKit.GOLD
	if c > 0.0:
		return Color("#f97316")
	return UiKit.BAD


var retire_scope_team := true


func retirements() -> Control:
	return hub.pages_league_players.retirements()


## Free-agent signings from one round of offers (FA day or in-season week).
func signings(label: String, signed: Array) -> Control:
	return hub.pages_league_players.signings(label, signed)


func _signings_table(signed: Array) -> Control:
	return hub.pages_league_players._signings_table(signed)


# --- data helpers --------------------------------------------------------------------

## Per-soldier totals for the current season: Array of dicts
## {soldier, team, matches, kills, deaths, assists, damage, shots, hits, headshots, mvps}.
func season_totals() -> Array:
	return SeasonReview.totals(_season())


func _soldier(id: int) -> Soldier:
	for t in _season().league.teams:
		for s in t.roster:
			if s.id == id:
				return s
	return null


## A soldier by id wherever he is: a roster, the free-agent pool or the retired list (null if none).
func _soldier_any(id: int) -> Soldier:
	if id <= 0:
		return null
	var s := _soldier(id)
	if s != null:
		return s
	for f in _season().league.free_agents:
		if f.id == id:
			return f
	for r in _season().retirements:
		if r["soldier"].id == id:
			return r["soldier"]
	return null


func _team_of(s: Soldier) -> Team:
	return _season().league.team_of(s)


func _grade(s: Soldier) -> String:
	return s.potential_text()


# --- trades -------------------------------------------------------------------------

var _trade_partner: Team
var _trade_give: Array = []
var _trade_get: Array = []
var _trade_counter: Dictionary = {}
var _trade_msg := ""
var _trade_msg_color := UiKit.MUTED


func _ai_teams() -> Array:
	return hub.pages_trade._ai_teams()


## Opens the trade builder with `partner` (keeps the current one when null) and optionally
## drops an asset onto either side.
func open_trade(partner: Team = null, get_asset: Dictionary = {}, give_asset: Dictionary = {}) -> void:
	hub.pages_trade.open_trade(partner, get_asset, give_asset)


func trade_center() -> Control:
	return hub.pages_trade.trade_center()


## The Personnel pane's Trades view: a card into the manual Trade Center builder, incoming offers,
## then the trade block (your blocked players + links to the league block and your block editor).
## Offer/block actions refresh it via hub.replace("Trade Offers"/"Trade Block").
func trade_hub() -> Control:
	return hub.pages_trade.trade_hub()


## Players other teams are shopping. Click for the card; "Shop him" opens the Trade Center with him asked for.
func league_block() -> Control:
	return hub.pages_trade.league_block()


func trade_offers() -> Control:
	return hub.pages_trade.trade_offers()


func trade_block() -> Control:
	return hub.pages_trade.trade_block()


func trade_log() -> Control:
	return hub.pages_trade.trade_log()


# --- Weekly News --------------------------------------------------------------------

const NEWS_MAIN_W := 820
const NEWS_SIDE_W := 360
const NEWS_INK := Color("#e8e4da")
const NEWS_RULE := Color(1, 1, 1, 0.12)


static func _grade_color(g: String) -> Color:
	match g.left(1):
		"A":
			return UiKit.GOOD
		"B":
			return UiKit.INFO
		"C":
			return UiKit.GOLD
		"D", "F":
			return UiKit.BAD
	return UiKit.MUTED


## One Weekly News issue laid out like a sports site's feature page: the paper's masthead, the
## kicker, headline, dek and byline, the story in a serif column with the pull quote set in after
## the second paragraph, a box-score/standings sidebar, the league roundup and issue navigation.
func news_article(i: int) -> Control:
	return hub.pages_news.news_article(i)


## Every issue, newest first, grouped by season. Unread issues carry a NEW tag.
func news_archive() -> Control:
	return hub.pages_news.news_archive()


var _recap_step := ""
const RECAP_ROWS := 12


## Offseason recap: what happened in one finished step (re-signing, the draft, each free-agency
## day, the final preseason signings). A button row switches step; the default is the latest.
func offseason_recap(step := "") -> Control:
	return hub.pages_news.offseason_recap(step)


## BBCode news line for one trade log entry, with player reactions.
func trade_headline(e: Dictionary) -> String:
	return hub.pages_news.trade_headline(e)


static func _join_or_nothing(list: Array) -> String:
	return "nothing" if list.is_empty() else ", ".join(PackedStringArray(list))
