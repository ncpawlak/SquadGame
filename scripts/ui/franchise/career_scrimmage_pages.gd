class_name CareerScrimmagePages
extends RefCounted
## Career mode's camp scrimmage page (CareerScrimmage): who the staff picked and why, and Play (picked) / Watch / Sim.

var hub
var _due_year := -1


func _init(h) -> void:
	hub = h


## True once per camp while the scrimmage is still open: the hub stops there before camp closes.
func due() -> bool:
	var s: Season = hub.season
	if not CareerScrimmage.pending(s) or _due_year == s.year:
		return false
	_due_year = s.year
	return true


## Opens the page if the scrimmage is due (see due()). Returns true when it did.
func stop() -> bool:
	if not due():
		return false
	stop_after_due()
	return true


func stop_after_due() -> void:
	open()
	hub.app.toast("Camp scrimmage: %s Advance again to sim it." % CareerScrimmage.selection(hub.season)["why"])


func open() -> void:
	hub.open("Camp Scrimmage", page)


## The player hub's to-do line: "" when there is no scrimmage this camp.
func status() -> String:
	var s: Season = hub.season
	if CareerScrimmage.club(s) == null:
		return ""
	if not s.camp.scrimmage.is_empty():
		return "Played  ·  %s" % (s.camp.scrimmage["result"] as MatchResult).score_line()
	if not CareerScrimmage.pending(s):
		return CareerScrimmage.block(s)
	var sel := CareerScrimmage.selection(s)
	return ("Picked  ·  %s" % ("Team Blue" if sel["blue"].has(s.player) else "Team Red")) if sel["in"] else "Not picked  ·  watch or sim it"


func page() -> Control:
	var s: Season = hub.season
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	if CareerScrimmage.club(s) == null:
		v.add_child(UiKit.label(CareerScrimmage.block(s), 18, UiKit.MUTED))
		return v
	var sel := CareerScrimmage.selection(s)
	var played := not s.camp.scrimmage.is_empty()
	var band := UiKit.panel(UiKit.PANEL_HI, 8)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 18)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head: String = ("SCRIMMAGE PLAYED  ·  %s" % (s.camp.scrimmage["result"] as MatchResult).score_line()) if played else (
		"YOU'RE IN" if sel["in"] else "NOT PICKED")
	info.add_child(UiKit.display(head, 26, UiKit.GOOD if sel["in"] or played else UiKit.GOLD, true))
	var why := UiKit.label(String(sel["why"]), 16, Color.WHITE)
	why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(why)
	info.add_child(UiKit.label("The staff rank camp on OVR, projected OVR, potential, dev stars and who starts. Only the ten play; scrimmage XP goes to them.", 13, UiKit.MUTED))
	hb.add_child(info)
	for b in _buttons(s, sel, played):
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(b)
	band.add_child(hb)
	v.add_child(band)
	if sel["picked"].size() >= Scrimmage.SIDE * 2:
		var cols := HBoxContainer.new()
		cols.add_theme_constant_override("separation", 18)
		cols.add_child(_side(s, "TEAM BLUE", sel["blue"], Scrimmage.BLUE_COLOR))
		cols.add_child(_side(s, "TEAM RED", sel["red"], Scrimmage.RED_COLOR))
		v.add_child(cols)
	v.add_child(UiKit.heading("Staff rankings", 18))
	for i in sel["rows"].size():
		v.add_child(_rank_row(s, i + 1, sel["rows"][i], i < Scrimmage.SIDE * 2))
	return v


func _buttons(s: Season, sel: Dictionary, played: bool) -> Array:
	if played:
		return [UiKit.action_button("View result", func(): _result(), 18)]
	if not CareerScrimmage.pending(s):
		return []
	var out: Array = []
	if sel["in"]:
		var play := UiKit.action_button("Play Scrimmage", func():
			PilotInput.apply(s.settings)
			hub.watch_scrimmage(CareerScrimmage.make_match(s), s.player.id), 18)
		play.name = "CScrPlay"
		out.append(play)
	var watch: Button = UiKit.button("Watch", func(): hub.watch_scrimmage(CareerScrimmage.make_match(s)), 18) if sel["in"] else (
		UiKit.action_button("Watch Scrimmage", func(): hub.watch_scrimmage(CareerScrimmage.make_match(s)), 18))
	watch.name = "CScrWatch"
	out.append(watch)
	var sim := UiKit.button("Sim", func():
		if not CareerScrimmage.sim(s).is_empty():
			_result(), 18)
	sim.name = "CScrSim"
	out.append(sim)
	return out


func _result() -> void:
	hub.pages._camp_tab = &"report"
	hub.open("Scrimmage Result", hub.pages.scrimmage_result)


func _side(s: Season, title: String, members: Array, color: Color) -> Control:
	var p := UiKit.panel(UiKit.PANEL, 8)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_child(UiKit.display(title, 22, color, true))
	for so: Soldier in members:
		var me := so == s.player
		v.add_child(UiKit.label("%s%s  ·  %d" % [so.display_name(), "  (YOU)" if me else "", so.best_ovr()], 16, UiKit.GOLD if me else Color.WHITE))
	p.add_child(v)
	return p


func _rank_row(s: Season, rank: int, r: Dictionary, picked: bool) -> Control:
	var so: Soldier = r["soldier"]
	var me := so == s.player
	var p := UiKit.panel(UiKit.PANEL_HI if me else UiKit.PANEL, 4)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	var name_l := UiKit.label("#%d  %s%s" % [rank, so.display_name(), "  (YOU)" if me else ""], 15, UiKit.GOLD if me else Color.WHITE)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(name_l)
	for t in ["OVR %d" % r["ovr"], "PROJ %d" % r["proj"], Soldier.dev_stars(r["dev"]), "STARTER" if r["starter"] else ""]:
		var l := UiKit.label(t, 14, UiKit.MUTED)
		l.custom_minimum_size.x = 80
		hb.add_child(l)
	var tag := UiKit.label("PICKED" if picked else "OUT", 14, UiKit.GOOD if picked else UiKit.BAD)
	tag.custom_minimum_size.x = 70
	hb.add_child(tag)
	p.add_child(hb)
	return p
