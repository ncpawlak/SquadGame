class_name HubText
extends RefCounted
## HubText: functions split out of hub.gd unchanged (see that file). `hub` is the original object.

var hub: FranchiseHub

func open_standings() -> void:
	hub.open("Standings", hub.pages.standings)


## What the week card says when there is no match to show: {kicker, title, body, cta_text, cta, team}.
func _status_info(team: Team) -> Dictionary:
	var w := hub._shown_week()
	if hub.home_week != 0:
		var info := {"kicker": hub.season.week_label(w), "cta_text": "Scores & Schedule", "team": team,
			"cta": func(): hub.open("Scores & Schedule", func(): return hub.pages.scores(w))}
		if w <= hub.season.regular_weeks:
			info.merge({"title": "Bye Week", "body": "No match in %s. The squad trains." % hub.season.week_label(w)})
		elif hub.season.matches_for_week(w).is_empty():
			info.merge({"title": "To Be Decided", "body": "%s matchups are set by earlier playoff results." % hub.season.week_label(w)})
		else:
			info.merge({"title": "No Match", "body": "%s goes on without you." % hub.season.week_label(w)})
		return info
	if hub.season.phase == Season.PHASE_OFFSEASON:
		var champ := hub.season.champion
		var next_step := ""
		var target := hub.open_draft_room
		var cta := "Draft Room"
		match hub.season.offseason_stage:
			Season.OFF_RESIGN:
				next_step = "Re-sign your expiring players and catch up on the awards and retirements, then advance to free agency."
				target = hub.open_resign
				cta = "Re-sign Players"
			Season.OFF_FREE_AGENCY:
				next_step = "Free agency, day %d of %d: bid on soldiers before they sign elsewhere. The draft follows." % [hub.season.fa_day, Season.FA_DAYS]
				target = hub.open_free_agents
				cta = "Free Agents"
			Season.OFF_DRAFT:
				next_step = "Draft day is here: make your picks."
			Season.OFF_REVIEW:
				var over := -Contracts.apron_room(team, hub.season.cap_year())
				next_step = "Roster review: undrafted prospects are in free agency. Make your cuts and moves%s, then advance to training camp." % (
					(" ([color=#ef4444]%s over the apron[/color])" % Contracts.money(over)) if over > 0 else "")
				target = hub.open_contracts
				cta = "Contracts & Payroll"
			Season.OFF_CAMP:
				next_step = "Training camp: set every player's focus ([color=#38bdf8]%d without one[/color]), then start the season." % hub.season.camp.unplanned(team)
				target = hub.open_camp
				cta = "Training Camp"
			_:
				next_step = "Free agency is over. Week 1 needs exactly %d players (you have %d). Start the season when ready." % [Team.ROSTER_SIZE, team.roster.size()]
				target = hub.open_contracts
				cta = "Contracts & Payroll"
		return {"kicker": "%d champions" % hub.season.year, "title": champ.name if champ else "Season Complete", "team": champ if champ else team,
			"body": "The %d season is in the books.\n\n%s" % [hub.season.year, next_step], "cta_text": cta, "cta": target}
	if hub.season.preseason_camp:
		var first := hub.season.next_match_for(team)
		var opener := ""
		if first != null:
			opener = "\n\nWeek 1: %s [color=white]%s[/color]" % ["vs" if first.home == team else "@", UiKit.esc(first.opponent_of(team).name)]
		return {"kicker": "Preseason", "title": "Training Camp", "team": team, "cta_text": "Training Camp", "cta": hub.open_camp,
			"body": "The %d season starts after camp. Set every player's focus ([color=#38bdf8]%d without one[/color]), then start the season.%s" % [
				hub.season.year, hub.season.camp.unplanned(team), opener]}
	var m := hub.season.next_match_for(team)
	if m == null:
		var playoffs := hub.season.phase == Season.PHASE_PLAYOFFS
		return {"kicker": "Playoffs" if playoffs else "Season over", "title": "Eliminated" if playoffs else "Season Over", "team": team,
			"body": "The playoffs continue without you." if playoffs else "Your season is over.",
			"cta_text": "Playoff Picture", "cta": func(): hub.open("Playoff Picture", hub.pages.playoffs)}
	var opp := m.opponent_of(team)
	return {"kicker": hub.season.week_label(hub.season.week), "title": "Bye Week", "team": team, "cta_text": "Next Match Preview",
		"cta": func(): hub.open("Match Preview", func(): return hub.pages.preview(m)),
		"body": "No match this week. Your squad still trains.\n\nUp next: %s  %s %s[color=white]%s[/color]" % [
			hub.season.week_label(m.week), "vs" if m.home == team else "@", UiKit.logo_bb(opp, 26), UiKit.esc(opp.name)]}


func _status_body(team: Team) -> Control:
	var info := _status_info(team)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 40)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var logo := UiKit.logo_disc(info["team"], 210)
	row.add_child(logo)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_child(UiKit.display(String(info["kicker"]).to_upper(), 22, UiKit.ACCENT))
	var title := UiKit.display(String(info["title"]).to_upper(), 60, Color.WHITE, true)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(title)
	var body := UiKit.rich(info["body"], 19)
	body.add_theme_color_override("default_color", Color("#c3cad6"))
	col.add_child(body)
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	col.add_child(gap)
	var cta := UiKit.button(info["cta_text"], info["cta"], 18)
	UiKit.style_skewed(cta, Color(0, 0, 0, 0.45))
	cta.custom_minimum_size.y = 44
	cta.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(cta)
	row.add_child(col)
	return row
