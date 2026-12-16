class_name PilotPicker
extends Control
## Franchise PLAY: choose which of your five on the floor you pilot. The five stand on the lit LineupStage with a card under
## each (role, OVR, Aim / Handling / Physical / Mental, stamina). Shown before the match (PRE, over the matchup), and at
## every game break AFTER the GM's subs are confirmed (BREAK: keep him or switch; SUBBED_OUT: the GM took him off, pick
## who next). Bench soldiers are never offered.
##
## Mouse: click a man or his card, then the button. Pad / keys: left / right choose, A / Enter play, B / Esc back (PRE) or
## watch instead (at a break). `picked(soldier)` or `backed` fires once; the owner frees the picker.

signal picked(soldier: Soldier)
signal backed

const PRE := &"pre"
const BREAK := &"break"
const SUBBED_OUT := &"subout"
## LineupStage's V by slot index, left to right as it stands on the stage.
const STAGE_ORDER := [3, 0, 2, 1, 4]

var team: Team
var match_ref: ScheduledMatch
var kind := PRE
## The soldier piloted until now (BREAK / SUBBED_OUT), for "YOU NOW" and the button's wording.
var current: Soldier = null
## slot id -> Soldier on the floor (the team's lineup before the match; the engine's floor at a break).
var floor: Dictionary = {}
## The live match (stamina at a break); null before it.
var engine: MatchEngine = null
var use_3d := true
## The GM's outfit picks (TeamKit.picked_outfits), so the five wear what they will wear in the match.
var picks: Dictionary = {}
var selected := -1
var hovered := -1
var cards: Array = []   # PanelContainer per man, in order()
var go_button: Button
var back_button: Button
var _done := false


static func make(t: Team, m: ScheduledMatch, k: StringName, fl: Dictionary, now: Soldier = null, eng: MatchEngine = null) -> PilotPicker:
	var p := PilotPicker.new()
	p.name = "PilotPicker"
	p.team = t
	p.match_ref = m
	p.kind = k
	p.floor = fl
	p.current = now
	p.engine = eng
	return p


## Franchise PLAY from the hub's matchup (FranchiseHub.play_match): CHOOSE YOUR SOLDIER over it. PLAY AS opens the match in
## franchise PLAY (MatchViewer3D.gm_play); BACK just closes the picker. The hub keeps it in `pilot_picker` while it is up.
static func open_pre(hub: Node, m: ScheduledMatch) -> PilotPicker:
	var ut: Team = hub.season.user_team()
	var p := make(ut, m, PRE, ut.lineup)
	p.use_3d = hub.season.settings.viewer_3d
	p.picks = hub.outfit_picks
	var close := func() -> void:
		p.queue_free()
		hub.pilot_picker = null
	p.picked.connect(func(so: Soldier) -> void:
		close.call()
		PilotInput.apply(hub.season.settings)
		hub._open_match_viewer(m, so.id, true))
	p.backed.connect(close)
	hub.add_child(p)
	return p


## The floor's slots left to right as the men stand on the stage.
func order_slots() -> Array:
	var ids: Array = team.scheme.slot_ids()
	var out := []
	for i: int in STAGE_ORDER:
		if i < ids.size() and floor.get(ids[i]) != null:
			out.append(ids[i])
	for sid in ids:
		if not out.has(sid) and floor.get(sid) != null:
			out.append(sid)
	return out


func order() -> Array:
	var out := []
	for sid in order_slots():
		out.append(floor[sid])
	return out


func _ready() -> void:
	UiKit.install_fonts()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.015, 0.03, 0.95)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var mc := MarginContainer.new()
	mc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for k in ["left", "right"]:
		mc.add_theme_constant_override("margin_" + k, 60)
	for k in ["top", "bottom"]:
		mc.add_theme_constant_override("margin_" + k, 34)
	add_child(mc)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	mc.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	col.add_child(head)
	head.add_child(UiKit.team_logo(team, 52))
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 0)
	head.add_child(hv)
	hv.add_child(UiKit.display(title(), 34, Color.WHITE, true))
	hv.add_child(UiKit.label(subtitle(), 15, UiKit.MUTED))
	var kits := TeamKit.picked_outfits(match_ref.home, match_ref.away, picks)
	var stage := LineupStage.make(team, kits[0 if match_ref.home == team else 1], select_soldier, use_3d, floor)
	stage.custom_minimum_size.y = 300
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(stage)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	var slots := order_slots()
	for i in slots.size():
		var c := _card(slots[i], floor[slots[i]], i)
		row.add_child(c)
		cards.append(c)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 18)
	col.add_child(foot)
	back_button = UiKit.button("BACK" if kind == PRE else "WATCH INSTEAD", back, 18)
	back_button.name = "BackButton"
	foot.add_child(back_button)
	go_button = UiKit.primary_button("PICK A SOLDIER", confirm, 24)
	go_button.name = "GoButton"
	go_button.custom_minimum_size = Vector2(380, 54)
	foot.add_child(go_button)
	foot.add_child(UiKit.label("Mouse: click a man   ·   Pad: ◀ ▶ choose   A play   B %s" % ("back" if kind == PRE else "watch"), 14, UiKit.MUTED))
	if kind == BREAK and current != null:
		select_soldier(current)
	_refresh()


func title() -> String:
	match kind:
		BREAK:
			return "KEEP OR SWITCH"
		SUBBED_OUT:
			return "PICK WHO TO PLAY NEXT"
	return "CHOOSE YOUR SOLDIER"


func subtitle() -> String:
	var who := current.tag() if current != null else ""
	match kind:
		BREAK:
			return "Subs locked in. You are %s: stay with him, or take over another man on the floor for the next game." % who
		SUBBED_OUT:
			return "Subs locked in. You subbed %s out, so choose one of the five now on the floor." % who
	return "%s @ %s  ·  you play him over the shoulder; the other four are AI. You still make the subs at breaks." \
		% [match_ref.away.abbrev, match_ref.home.abbrev]


func stamina(so: Soldier) -> float:
	return engine.stamina_of(so) if engine != null else 1.0


func _card(sid: StringName, so: Soldier, idx: int) -> PanelContainer:
	var p := PanelContainer.new()
	p.name = "Card_" + so.tag()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.mouse_entered.connect(func() -> void: hover(idx))
	p.mouse_exited.connect(func() -> void: unhover(idx))
	p.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			if e.double_click:
				select(idx)
				confirm()
			else:
				select(idx))
	var mc := MarginContainer.new()
	mc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k in ["left", "right", "top", "bottom"]:
		mc.add_theme_constant_override("margin_" + k, 12)
	p.add_child(mc)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 4)
	mc.add_child(v)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(top)
	var nm := VBoxContainer.new()
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nm.add_theme_constant_override("separation", -2)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nm)
	nm.add_child(UiKit.label(team.scheme.label_for_slot(sid).to_upper(), 12, UiKit.accent_of(team)))
	nm.add_child(UiKit.display(so.tag(), 22, Color.WHITE, true))
	nm.add_child(UiKit.label(so.full_name(), 12, UiKit.MUTED))
	var ovr := team.ovr_in_slot(so, sid)
	top.add_child(UiKit.display(str(ovr), 38, UiKit.ovr_color(ovr), true))
	var st := so.effective_stats()
	for g in [[Stats.ACCURACY, "AIM"], [Stats.HANDLING, "HANDLING"], [Stats.PHYSICALITY, "PHYSICAL"], [Stats.MENTALITY, "MENTAL"]]:
		var r := Stats.group_rating(st, g[0])
		v.add_child(_bar(g[1], r / 100.0, str(r), UiKit.INFO))
	var sta := stamina(so)
	v.add_child(_bar("STAMINA", sta, "%d%%" % roundi(sta * 100.0), UiKit.GOOD if sta > 0.66 else (UiKit.GOLD if sta > 0.4 else UiKit.BAD)))
	if kind == BREAK and so == current:
		v.add_child(UiKit.label("● YOU NOW", 13, UiKit.GOLD))
	for ch in v.find_children("*", "Control", true, false):
		(ch as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _bar(label: String, f: float, val: String, col: Color) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var l := UiKit.label(label, 11, UiKit.MUTED)
	l.custom_minimum_size.x = 70
	h.add_child(l)
	var track := Control.new()
	track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	track.custom_minimum_size = Vector2(60, 8)
	track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bg := ColorRect.new()
	bg.color = Color(1, 1, 1, 0.08)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	track.add_child(bg)
	var fg := ColorRect.new()
	fg.color = col
	fg.anchor_bottom = 1.0
	fg.anchor_right = clampf(f, 0.0, 1.0)
	track.add_child(fg)
	h.add_child(track)
	var vl := UiKit.display(val, 14, Color.WHITE)
	vl.custom_minimum_size.x = 40
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(vl)
	return h


func select(i: int) -> void:
	if i < 0 or i >= cards.size() or _done:
		return
	var old := selected
	selected = i
	_refresh()
	if old >= 0 and old != i:
		_afterimage(cards[old], _plate(true))


## Mouse over a card: a lighter plate (a click selects him); leaving it fades the plate out as an afterimage.
func hover(i: int) -> void:
	hovered = i
	_refresh()


func unhover(i: int) -> void:
	if hovered != i:
		return
	hovered = -1
	_refresh()
	if i != selected and i < cards.size():
		_afterimage(cards[i], _plate(false, true))


## A card's plate fades and shrinks away (UiKit._hook_unselect's afterimage): the old selection, or a card the mouse left.
func _afterimage(card: Control, sb: StyleBox) -> void:
	if Fx.is_reduced() or not card.is_inside_tree() or card.size.x < 2.0:
		return
	var g := Panel.new()
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.add_theme_stylebox_override("panel", sb)
	g.set_anchors_preset(Control.PRESET_FULL_RECT)
	g.z_index = 1
	card.add_child(g)
	g.pivot_offset = card.size / 2.0
	var tw := g.create_tween().set_parallel()
	tw.tween_property(g, "modulate:a", 0.0, 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(g, "scale", Vector2(0.94, 0.94), 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(g.queue_free)


func _plate(on: bool, hot := false) -> StyleBox:
	if hot and not on:
		return UiKit.flat(Color(0.07, 0.085, 0.13, 0.95), 8, 2, Color(1, 1, 1, 0.45))
	return UiKit.flat(Color(0.08, 0.1, 0.16, 0.96) if on else Color(0.04, 0.05, 0.08, 0.92), 8, 3 if on else 1,
		UiKit.GOLD if on else Color(1, 1, 1, 0.12))


func select_soldier(so: Soldier) -> void:
	select(order().find(so))


## The man on the selected card (null when none is).
func selected_soldier() -> Soldier:
	var men := order()
	return men[selected] if selected >= 0 and selected < men.size() else null


## Plays the selected man.
func confirm() -> void:
	var so := selected_soldier()
	if _done or so == null:
		return
	_done = true
	picked.emit(so)


## BACK (before the match) or WATCH INSTEAD (at a break).
func back() -> void:
	if _done:
		return
	_done = true
	backed.emit()


## Pad and keys: this overlay owns them while it is open (nothing reaches the match or the hub behind it).
func _input(event: InputEvent) -> void:
	if _done or not is_visible_in_tree():
		return
	if event is InputEventMouse:
		return
	if event.is_action_pressed(&"ui_left", true):
		select(maxi(selected - 1, 0) if selected >= 0 else 0)
	elif event.is_action_pressed(&"ui_right", true):
		select(mini(selected + 1, cards.size() - 1) if selected >= 0 else 0)
	elif event.is_action_pressed(&"ui_accept"):
		confirm()
	elif event.is_action_pressed(&"ui_cancel"):
		back()
	elif not (event is InputEventKey or event is InputEventJoypadButton):
		return
	get_viewport().set_input_as_handled()


func _refresh() -> void:
	for i in cards.size():
		(cards[i] as PanelContainer).add_theme_stylebox_override("panel", _plate(i == selected, i == hovered))
	if go_button == null:
		return
	var so := selected_soldier()
	go_button.disabled = so == null
	if so == null:
		go_button.text = "PICK A SOLDIER"
	elif kind == BREAK and so == current:
		go_button.text = "KEEP PLAYING AS %s" % so.tag()
	elif kind == BREAK:
		go_button.text = "SWITCH TO %s" % so.tag()
	else:
		go_button.text = "PLAY AS %s" % so.tag()
