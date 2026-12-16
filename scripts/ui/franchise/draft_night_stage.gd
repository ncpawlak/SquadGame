class_name DraftNightStage
extends Control
## Animated Draft Night for player mode. Presentation only: PlayerDraft.run has already decided every pick and this
## plays `res` back. Shows picks 1-3, fast-forwards, the two picks before yours, then yours (gold card, confetti,
## a Congratulations popup). Undrafted: the last picks, "the draft is over", then the UNDRAFTED card. A ticker lists
## every pick as it goes; Skip (or reduced motion) jumps straight to the end.

const CLOCK_SECS := 1.5
const MY_CLOCK_SECS := 2.6
const CARD_SECS := 1.7
const FF_SECS := 1.3
const OVER_SECS := 1.6
const LEAD_IN := 2

var season: Season
var res: Dictionary
var on_done: Callable
var _stage: Control
var _ticker: HBoxContainer
var _ticker_scroll: ScrollContainer
var _skip: Button
var _shown := 0
var _finished := false
var _gen := 0


static func make(s: Season, result: Dictionary, done: Callable) -> Control:
	var n := DraftNightStage.new()
	n.season = s
	n.res = result
	n.on_done = done
	n.name = "DraftNight"
	n.set_anchors_preset(Control.PRESET_FULL_RECT)
	n._build()
	return FrontEnd.backdrop_wrap(n)


## Which pick numbers get a full on-the-clock + card beat. 0 marks a fast-forward through the picks in between.
## `mine` is the player's pick (0 = undrafted), `total` the picks made.
static func beats(total: int, mine: int) -> Array:
	var out: Array = []
	var last := mine if mine > 0 else total
	if last <= 3 + LEAD_IN + 1:
		for i in range(1, last + 1):
			out.append(i)
		return out
	out.append_array([1, 2, 3])
	var from := last - LEAD_IN if mine > 0 else last - LEAD_IN + 1
	out.append(0)
	for i in range(from, last + 1):
		out.append(i)
	return out


func _build() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	var m := FrontEnd.margin(root, 40, 28)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(m)
	var top := HBoxContainer.new()
	root.add_child(top)
	var d := season.player_draft
	var tb := FrontEnd.title_block("%d PSL DRAFT  ·  NEW CAREER  ·  STEP 4 OF 4" % season.year, "DRAFT NIGHT", FrontEnd.CAREER, 44)
	tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(tb)
	_skip = UiKit.button("Skip to my pick" if int(res["pick"]) > 0 else "Skip to the end", _finish, 16)
	_skip.custom_minimum_size = UiKit.NAV_SECONDARY_SIZE
	_skip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_skip)
	_stage = Control.new()
	_stage.name = "Stage"
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_stage)
	var bar := UiKit.panel(Color(0.04, 0.06, 0.1, 0.9), 8)
	root.add_child(bar)
	_ticker_scroll = ScrollContainer.new()
	_ticker_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_ticker_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_ticker_scroll.custom_minimum_size.y = 30
	bar.add_child(_ticker_scroll)
	_ticker = HBoxContainer.new()
	_ticker.name = "Ticker"
	_ticker.add_theme_constant_override("separation", 26)
	_ticker_scroll.add_child(_ticker)
	_ticker.resized.connect(func(): _ticker_scroll.scroll_horizontal = int(_ticker.size.x))
	_ticker.add_child(UiKit.label("  PICKS  ·  %d rounds, %d picks" % [Draft.ROUNDS, d.order.size()], 14, FrontEnd.CAREER))


func _ready() -> void:
	if Fx.is_reduced():
		_finish.call_deferred()
	else:
		_play.call_deferred()


func _picks() -> Array:
	return res["picks"]


func _row(pick: int) -> Dictionary:
	return _picks()[pick - 1]


func _wait(secs: float) -> bool:
	var g := _gen
	await get_tree().create_timer(secs).timeout
	return is_inside_tree() and g == _gen and not _finished


func _play() -> void:
	var mine := int(res["pick"])
	for b in beats(_picks().size(), mine):
		if b == 0:
			_set_stage(_ff_card())
			if not await _wait(FF_SECS):
				return
			continue
		var row := _row(b)
		_ticker_to(b - 1)
		var is_me: bool = b == mine
		_set_stage(_clock_card(row["team"], b, is_me))
		if not await _wait(MY_CLOCK_SECS if is_me else CLOCK_SECS):
			return
		if is_me:
			_finish()
			return
		_set_stage(_pick_card(row, false))
		_ticker_to(b)
		if not await _wait(CARD_SECS):
			return
	if mine == 0:
		_ticker_to(_picks().size())
		_set_stage(_over_card())
		if not await _wait(OVER_SECS):
			return
	_finish()


## Jump to the end: every pick up to yours on the ticker, then your card (or UNDRAFTED).
func _finish() -> void:
	if _finished:
		return
	_finished = true
	_gen += 1
	if is_instance_valid(_skip):
		_skip.visible = false
	var mine := int(res["pick"])
	if mine > 0:
		_ticker_to(mine)
		var card := _pick_card(_row(mine), true)
		_set_stage(card)
		_celebrate(card, _row(mine)["team"])
		add_child(_congrats(_row(mine)["team"], mine))
	else:
		_ticker_to(_picks().size())
		_set_stage(_undrafted_card())


func _set_stage(c: Control) -> void:
	for ch in _stage.get_children():
		ch.queue_free()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage.add_child(c)
	if not _finished or not Fx.is_reduced():
		UiKit.fade_in(c, 0.0, 0.2)


func _ticker_to(n: int) -> void:
	while _shown < mini(n, _picks().size()):
		var row: Dictionary = _picks()[_shown]
		var q: Prospect = row["prospect"]
		var me: bool = q.soldier == season.player
		var t: Team = row["team"]
		var l := UiKit.label("%d. %s  %s" % [row["pick"], t.abbrev, q.soldier.full_name() + ("  (YOU)" if me else "")], 15, UiKit.GOLD if me else UiKit.TEXT)
		_ticker.add_child(l)
		_shown += 1


func _round_text(pick: int) -> String:
	var d := season.player_draft
	var per := maxi(1, d.order.size() / Draft.ROUNDS)
	return "ROUND %d  ·  PICK %d" % [(pick - 1) / per + 1, pick]


func _centered(v: Control) -> Control:
	var c := CenterContainer.new()
	c.add_child(v)
	return c


func _clock_card(t: Team, pick: int, mine: bool) -> Control:
	var v := VBoxContainer.new()
	v.name = "OnTheClock"
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	var lc := CenterContainer.new()
	v.add_child(lc)
	var disc := UiKit.logo_disc(t, 260)
	lc.add_child(disc)
	var nm := UiKit.display(t.name.to_upper(), 52, Color.WHITE, true)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(nm)
	var pk := UiKit.display("%s  ·  ON THE CLOCK" % _round_text(pick), 26, UiKit.accent_of(t), true)
	pk.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(pk)
	var secs := MY_CLOCK_SECS if mine else CLOCK_SECS
	var clock := UiKit.display("0:%02d" % ceili(secs * 4.0), 40, UiKit.GOLD, true)
	clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(clock)
	var tw := clock.create_tween()
	tw.tween_method(func(x: float): clock.text = "0:%02d" % ceili(x), secs * 4.0, 0.0, secs)
	if mine:
		var hint := UiKit.label("Your phone is buzzing…", 20, UiKit.MUTED)
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(hint)
		Fx.wobble(disc, 0.03, 0.4)
	return _centered(v)


func _ff_card() -> Control:
	var v := VBoxContainer.new()
	v.name = "FastForward"
	v.add_theme_constant_override("separation", 10)
	var t := UiKit.display("▸▸  THE DRAFT ROLLS ON", 44, UiKit.MUTED, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var mine := int(res["pick"])
	var to := (mine - LEAD_IN - 1) if mine > 0 else (_picks().size() - LEAD_IN)
	var n := UiKit.display("PICK 4", 64, Color.WHITE, true)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(n)
	var tw := n.create_tween()
	tw.tween_method(func(x: float):
		var p := roundi(x)
		n.text = "PICK %d" % p
		_ticker_to(p), 4.0, float(to), FF_SECS * 0.85)
	return _centered(v)


func _pick_card(row: Dictionary, mine: bool) -> Control:
	var t: Team = row["team"]
	var q: Prospect = row["prospect"]
	var s := q.soldier
	var pick: int = row["pick"]
	var card := PanelContainer.new()
	card.name = "MyPick" if mine else "PickCard"
	var border := UiKit.GOLD if mine else UiKit.accent_of(t)
	card.add_theme_stylebox_override("panel", UiKit.flat(Color(0.06, 0.09, 0.15, 0.96), 18, 6 if mine else 3, border))
	card.custom_minimum_size = Vector2(940, 420)
	var mg := FrontEnd.margin(HBoxContainer.new(), 28)
	card.add_child(mg)
	var h: HBoxContainer = mg.get_child(0)
	h.add_theme_constant_override("separation", 34)
	var pcc := CenterContainer.new()
	h.add_child(pcc)
	pcc.add_child(Portrait.new(s, 300, border, t))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(v)
	var tr := HBoxContainer.new()
	tr.add_theme_constant_override("separation", 12)
	v.add_child(tr)
	tr.add_child(UiKit.team_logo(t, 48))
	tr.add_child(UiKit.display("%s  ·  %s" % [_round_text(pick), t.abbrev], 24, UiKit.accent_of(t), true))
	v.add_child(UiKit.display(s.first_name.to_upper(), 34, UiKit.MUTED, true))
	v.add_child(UiKit.display(s.last_name.to_upper(), 64, Color.WHITE, true))
	if s.callsign != "":
		v.add_child(UiKit.label("\"%s\"" % s.callsign, 22, UiKit.GOLD))
	var role := q.listed_role
	v.add_child(UiKit.label("%s  ·  Age %d  ·  OVR %d" % [String(Scheme.ROLE_NAMES[role]), s.age, s.ovr_at_role(role)], 18, UiKit.TEXT))
	if s.home_state != "":
		v.add_child(UiKit.label("From %s" % s.home_state, 16, UiKit.MUTED))
	if mine:
		var proj := int(res["projected"])
		var diff := proj - pick
		var how := "about where you were projected"
		if diff >= 3:
			how = "%d spots earlier than projected" % diff
		elif diff <= -3:
			how = "%d spots later than projected" % -diff
		v.add_child(UiKit.label("%s  ·  Projected %s, went %s, %s" % [Backstory.story_name(season.player.backstory), UiKit.ordinal(proj), UiKit.ordinal(pick), how], 16, UiKit.GOOD))
		v.add_child(UiKit.display("★  YOUR PICK  ★", 26, UiKit.GOLD, true))
	return _centered(card)


func _celebrate(holder: Control, t: Team) -> void:
	if Fx.is_reduced():
		return
	var card: Control = holder.get_child(0)
	var tw := card.create_tween().set_loops(4)
	tw.tween_property(card, "modulate", Color(1.25, 1.18, 0.9), 0.35)
	tw.tween_property(card, "modulate", Color.WHITE, 0.35)
	var size_now := get_viewport_rect().size
	for side in [0.2, 0.8]:
		var p := CPUParticles2D.new()
		p.one_shot = true
		p.amount = 90
		p.lifetime = 2.4
		p.explosiveness = 0.9
		p.position = Vector2(size_now.x * side, size_now.y * 0.35)
		p.direction = Vector2(0, -1)
		p.spread = 70.0
		p.initial_velocity_min = 320.0
		p.initial_velocity_max = 620.0
		p.gravity = Vector2(0, 520)
		p.scale_amount_min = 5.0
		p.scale_amount_max = 9.0
		var g := Gradient.new()
		g.set_color(0, t.color.lightened(0.2))
		g.set_color(1, UiKit.GOLD)
		p.color_initial_ramp = g
		add_child(p)
		p.emitting = true


func _congrats(t: Team, pick: int) -> Control:
	var dim := ColorRect.new()
	dim.name = "Congrats"
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.add_child(c)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiKit.flat(Color(0.08, 0.07, 0.04, 0.98), 16, 3, UiKit.GOLD))
	p.custom_minimum_size = Vector2(760, 0)
	c.add_child(p)
	var m := FrontEnd.margin(VBoxContainer.new(), 30)
	p.add_child(m)
	var v: VBoxContainer = m.get_child(0)
	v.add_theme_constant_override("separation", 14)
	var t1 := UiKit.display("CONGRATULATIONS!", 48, UiKit.GOLD, true)
	t1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t1)
	var lc := CenterContainer.new()
	v.add_child(lc)
	lc.add_child(UiKit.logo_disc(t, 130))
	var s := season.player
	var t2 := UiKit.label("%s \"%s\" %s, the %s have selected you in %s." % [s.first_name, s.callsign, s.last_name, t.name, _round_text(pick).to_lower().replace("  ·  ", ", ")], 20, UiKit.TEXT)
	t2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t2)
	var bc := CenterContainer.new()
	v.add_child(bc)
	var go := UiKit.primary_button("Continue to your contract", on_done, 22)
	go.custom_minimum_size = Vector2(360, 54)
	bc.add_child(go)
	go.call_deferred("grab_focus")
	if not Fx.is_reduced():
		dim.modulate.a = 0.0
		dim.create_tween().tween_property(dim, "modulate:a", 1.0, 0.3).set_delay(1.1)
	return dim


func _over_card() -> Control:
	var t := UiKit.display("THE DRAFT IS OVER", 72, UiKit.MUTED, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return _centered(t)


func _undrafted_card() -> Control:
	var v := VBoxContainer.new()
	v.name = "Undrafted"
	v.add_theme_constant_override("separation", 16)
	var pc := CenterContainer.new()
	v.add_child(pc)
	pc.add_child(Portrait.new(season.player, 240, UiKit.BAD))
	var t := UiKit.display("UNDRAFTED", 110, UiKit.BAD, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var s := UiKit.label("%d picks. None of them were you.\n%s" % [_picks().size(), PlayerDraft.story(season)], 20, UiKit.TEXT)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.custom_minimum_size.x = 900
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(s)
	var gc := CenterContainer.new()
	v.add_child(gc)
	var go := UiKit.primary_button("Continue", on_done, 22)
	go.custom_minimum_size = Vector2(320, 52)
	gc.add_child(go)
	go.call_deferred("grab_focus")
	return _centered(v)
