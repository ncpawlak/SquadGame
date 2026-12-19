class_name DraftNightStage
extends Control
## Animated Draft Night for player mode. Presentation only: PlayerDraft.run has already decided every pick and this
## plays `res` back. Shows picks 1-3, rolls through the middle at a steady pace, the two picks before yours (the clock
## runs longer as yours nears), then yours (THE PICK IS IN, gold card, confetti; the card then rises to the top as the contract box slides up). Undrafted:
## the last picks, "the draft is over", then the UNDRAFTED card. Every pick gets a beat: the team on the clock, THE
## PICK IS IN, then the card slides in and the name is revealed. A ticker lists every pick as it goes; Skip (or
## reduced motion) jumps straight to the end.

const CLOCK_SECS := 3.0
const NEAR_CLOCK_SECS := 3.8
const MY_CLOCK_SECS := 5.5
const PICK_IN_SECS := 1.4
const MY_PICK_IN_SECS := 2.4
const CARD_SECS := 3.6
const FF_PER_PICK := 0.45
const FF_MIN_SECS := 3.0
const FF_MAX_SECS := 10.0
const FF_HOLD := 0.9
const OVER_SECS := 2.4
const SLIDE_SECS := 0.55
const CONGRATS_DELAY := 3.0
const LEAD_IN := 2

var season: Season
var res: Dictionary
var on_done: Callable
var _stage: Control
var _ticker: HBoxContainer
var _ticker_scroll: ScrollContainer
var _bar: Control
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


## Seconds a team spends on the clock: the same for every pick, longer for the picks just before the player's, and
## longest for his own. Never shortens as the night goes on.
static func clock_secs(pick: int, mine: int) -> float:
	if mine > 0 and pick == mine:
		return MY_CLOCK_SECS
	if mine > 0 and pick < mine and pick >= mine - LEAD_IN:
		return NEAR_CLOCK_SECS
	return CLOCK_SECS


## Seconds the roll through `picks` skipped picks takes: a steady FF_PER_PICK each, held between the bounds.
static func ff_secs(picks: int) -> float:
	return clampf(picks * FF_PER_PICK, FF_MIN_SECS, FF_MAX_SECS)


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
	_bar = bar
	_ticker_scroll = ScrollContainer.new()
	_ticker_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_ticker_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_ticker_scroll.custom_minimum_size.y = 30
	bar.add_child(_ticker_scroll)
	_ticker = HBoxContainer.new()
	_ticker.name = "Ticker"
	_ticker.add_theme_constant_override("separation", 26)
	_ticker_scroll.add_child(_ticker)
	var hb := _ticker_scroll.get_h_scroll_bar()
	hb.changed.connect(func(): _ticker_scroll.scroll_horizontal = int(hb.max_value))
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
			var to := _ff_to()
			var secs := ff_secs(to - 3)
			_set_stage(_ff_card(to, secs))
			if not await _wait(secs + FF_HOLD):
				return
			continue
		var row := _row(b)
		_ticker_to(b - 1)
		var is_me: bool = b == mine
		var clock := clock_secs(b, mine)
		_set_stage(_clock_card(row["team"], b, is_me, clock))
		if not await _wait(clock):
			return
		_set_stage(_pick_in_card(row["team"], b, is_me))
		if not await _wait(MY_PICK_IN_SECS if is_me else PICK_IN_SECS):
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
		var box := _congrats(_row(mine)["team"], mine)
		add_child(box)
		_dock(card, box)
	else:
		_ticker_to(_picks().size())
		_set_stage(_undrafted_card())


## Swap the stage: the old slide leaves to the left and fades, the new one eases in from the right.
func _set_stage(c: Control) -> void:
	var w := maxf(_stage.size.x, 400.0)
	var reduced := Fx.is_reduced()
	for ch in _stage.get_children():
		if reduced or not ch is Control:
			ch.queue_free()
			continue
		var out := ch.create_tween().set_parallel()
		out.tween_property(ch, "position:x", -w * 0.22, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		out.tween_property(ch, "modulate:a", 0.0, 0.25)
		out.chain().tween_callback(ch.queue_free)
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage.add_child(c)
	if reduced:
		return
	c.position.x = w * 0.3
	c.modulate.a = 0.0
	var tw := c.create_tween().set_parallel()
	tw.tween_property(c, "position:x", 0.0, SLIDE_SECS).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT).set_delay(0.08)
	tw.tween_property(c, "modulate:a", 1.0, 0.3).set_delay(0.08)


func _ticker_to(n: int) -> void:
	var newest: Label = null
	while _shown < mini(n, _picks().size()):
		var row: Dictionary = _picks()[_shown]
		var q: Prospect = row["prospect"]
		var me: bool = q.soldier == season.player
		var t: Team = row["team"]
		var l := UiKit.label("%d. %s  %s" % [row["pick"], t.abbrev, q.soldier.full_name() + ("  (YOU)" if me else "")], 15, UiKit.GOLD if me else UiKit.TEXT)
		_ticker.add_child(l)
		UiKit.fade_in(l, 0.0, 0.35)
		newest = l
		_shown += 1
	if newest != null:
		Fx.pop(newest, 1.35, 0.4)
		_glow(newest, 0.0, 0.9)


## Brighten a control's own drawing (self_modulate) and ease back, so it never fights a fade on modulate.
func _glow(c: CanvasItem, delay: float, dur_s := 0.7, boost := 0.9) -> void:
	if Fx.is_reduced():
		return
	var tw := c.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(c, "self_modulate", Color(1.0 + boost, 1.0 + boost, 1.0 + boost * 0.7), dur_s * 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "self_modulate", Color.WHITE, dur_s * 0.8).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)


## Type a label on, left to right, after `delay`.
func _type_on(l: Label, delay: float, dur_s: float) -> void:
	if Fx.is_reduced():
		return
	l.visible_ratio = 0.0
	var tw := l.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(l, "visible_ratio", 1.0, dur_s)


## A bright diagonal band that sweeps across `c` once, after `delay` (start it after the slide has settled).
func _shine(c: Control, delay: float, col := Color(1, 1, 1, 0.16)) -> void:
	if Fx.is_reduced():
		return
	var tw := c.create_tween()
	tw.tween_interval(delay)
	tw.tween_callback(func():
		var clip := Control.new()
		clip.top_level = true
		clip.clip_contents = true
		clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip.z_index = 30
		c.add_child(clip)
		var r := c.get_global_rect()
		clip.global_position = r.position
		clip.size = r.size
		var band := ColorRect.new()
		band.color = col
		band.mouse_filter = Control.MOUSE_FILTER_IGNORE
		band.size = Vector2(maxf(36.0, r.size.y * 0.14), r.size.y * 2.2)
		band.rotation = 0.35
		band.position = Vector2(-band.size.x * 2.5, -r.size.y * 0.6)
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		band.material = mat
		clip.add_child(band)
		var t2 := clip.create_tween()
		t2.tween_property(band, "position:x", r.size.x + band.size.x, 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		t2.tween_callback(clip.queue_free))


## A full-screen colour flash (the room's cameras going off).
func _screen_flash(col: Color, delay := 0.0, dur_s := 0.9) -> void:
	if Fx.is_reduced():
		return
	var r := ColorRect.new()
	r.color = Color(col, 0.0)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(r)
	var tw := r.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(r, "color:a", col.a, dur_s * 0.12)
	tw.tween_property(r, "color:a", 0.0, dur_s * 0.88).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(r.queue_free)


func _round_text(pick: int) -> String:
	var d := season.player_draft
	var per := maxi(1, d.order.size() / Draft.ROUNDS)
	return "ROUND %d  ·  PICK %d" % [(pick - 1) / per + 1, pick]


func _centered(v: Control) -> Control:
	var c := CenterContainer.new()
	c.add_child(v)
	return c


func _clock_card(t: Team, pick: int, mine: bool, secs: float) -> Control:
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
	var clock := UiKit.display("0:%02d" % ceili(secs * 4.0), 40, UiKit.GOLD, true)
	clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(clock)
	Fx.stamp(disc, 0.1, 0.35)
	_type_on(nm, 0.3, 0.5)
	UiKit.fade_in(pk, 0.6, 0.35)
	UiKit.fade_in(clock, 0.75, 0.3)
	var last := [ceili(secs * 4.0)]
	var tick := func(x: float) -> void:
		var n := ceili(x)
		clock.text = "0:%02d" % n
		if n != last[0]:
			last[0] = n
			if n <= 5:
				clock.add_theme_color_override("font_color", UiKit.BAD)
				Fx.pop(clock, 1.18, 0.22)
	clock.create_tween().tween_method(tick, secs * 4.0, 0.0, secs)
	if mine:
		var hint := UiKit.label("Your phone is buzzing…", 20, UiKit.MUTED)
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(hint)
		UiKit.fade_in(hint, 1.4, 0.5)
		for at in [0.6, 1.9, 3.2, 4.5]:
			Fx.wobble(disc, 0.03, at)
	return _centered(v)


## The beat between the clock running out and the card: the commissioner has the card.
func _pick_in_card(t: Team, pick: int, mine: bool) -> Control:
	var v := VBoxContainer.new()
	v.name = "PickIsIn"
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 16)
	var lc := CenterContainer.new()
	v.add_child(lc)
	var disc := UiKit.logo_disc(t, 150)
	lc.add_child(disc)
	var head := UiKit.display("THE PICK IS IN", 96, UiKit.GOLD if mine else Color.WHITE, true)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(head)
	var sub := UiKit.label("With pick %d in the %d PSL Draft, the %s select…" % [pick, season.year, t.name], 24, UiKit.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	Fx.stamp(head, 0.05, 2.2)
	_glow(head, 0.4, 0.8)
	Fx.stamp(disc, 0.2, 0.4)
	_type_on(sub, 0.45, 1.2 if mine else 0.7)
	_shine(head, SLIDE_SECS + 0.1, Color(1, 0.9, 0.6, 0.22) if mine else Color(1, 1, 1, 0.16))
	if mine:
		Fx.wobble(disc, 0.05, 0.9)
		_screen_flash(Color(1, 0.85, 0.45, 0.18), 0.15, 0.8)
	return _centered(v)


func _ff_to() -> int:
	var mine := int(res["pick"])
	return (mine - LEAD_IN - 1) if mine > 0 else (_picks().size() - LEAD_IN)


## The roll through the middle picks: a steady count, each pick's team and name shown as it goes by.
func _ff_card(to: int, secs: float) -> Control:
	var v := VBoxContainer.new()
	v.name = "FastForward"
	v.add_theme_constant_override("separation", 10)
	var t := UiKit.display("▸▸  THE DRAFT ROLLS ON", 44, UiKit.MUTED, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var n := UiKit.display("PICK 4", 72, Color.WHITE, true)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(n)
	var who := UiKit.label(" ", 24, UiKit.TEXT)
	who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	who.custom_minimum_size.x = 820
	v.add_child(who)
	UiKit.fade_in(t, 0.1, 0.4)
	var last := [0]
	var step := func(x: float) -> void:
		var p := clampi(floori(x), 4, to)
		if p == last[0]:
			return
		last[0] = p
		var r := _row(p)
		n.text = "PICK %d" % p
		who.text = "%s  ·  %s" % [(r["team"] as Team).name.to_upper(), (r["prospect"] as Prospect).soldier.full_name()]
		_ticker_to(p)
		Fx.pop(n, 1.1, 0.2)
	var tw := n.create_tween()
	tw.tween_interval(0.3)
	tw.tween_method(step, 4.0, float(to) + 0.999, secs)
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
	var portrait := Portrait.new(s, 300, border, t)
	pcc.add_child(portrait)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(v)
	var tr := HBoxContainer.new()
	tr.add_theme_constant_override("separation", 12)
	v.add_child(tr)
	var logo := UiKit.team_logo(t, 48)
	tr.add_child(logo)
	var rt := UiKit.display("%s  ·  %s" % [_round_text(pick), t.abbrev], 24, UiKit.accent_of(t), true)
	tr.add_child(rt)
	var first := UiKit.display(s.first_name.to_upper(), 34, UiKit.MUTED, true)
	v.add_child(first)
	var last := UiKit.display(s.last_name.to_upper(), 64, Color.WHITE, true)
	v.add_child(last)
	var extras: Array = []
	if s.callsign != "":
		extras.append(UiKit.label("\"%s\"" % s.callsign, 22, UiKit.GOLD))
	var role := q.listed_role
	extras.append(UiKit.label("%s  ·  Age %d  ·  OVR %d" % [String(Scheme.ROLE_NAMES[role]), s.age, s.ovr_at_role(role)], 18, UiKit.TEXT))
	if s.home_state != "":
		extras.append(UiKit.label("From %s" % s.home_state, 16, UiKit.MUTED))
	var badge: Label = null
	if mine:
		var proj := int(res["projected"])
		var diff := proj - pick
		var how := "about where you were projected"
		if diff >= 3:
			how = "%d spots earlier than projected" % diff
		elif diff <= -3:
			how = "%d spots later than projected" % -diff
		extras.append(UiKit.label("%s  ·  Projected %s, went %s, %s" % [Backstory.story_name(season.player.backstory), UiKit.ordinal(proj), UiKit.ordinal(pick), how], 16, UiKit.GOOD))
		badge = UiKit.display("★  YOUR PICK  ★", 26, UiKit.GOLD, true)
		extras.append(badge)
	for e in extras:
		v.add_child(e)
	# The reveal: portrait and crest first, then the name types on and flares, then the details.
	var k := 1.6 if mine else 1.0
	Fx.reveal(portrait, 0.2 * k, 0.45)
	Fx.stamp(logo, 0.3 * k, 2.2)
	UiKit.fade_in(rt, 0.35 * k, 0.3)
	UiKit.fade_in(first, 0.5 * k, 0.35)
	_type_on(last, 0.65 * k, 0.5 * k)
	_glow(last, 0.65 * k + 0.5 * k, 0.8, 1.2)
	for i in extras.size():
		if extras[i] == badge:
			Fx.stamp(badge, 1.6 * k, 2.4)
		else:
			UiKit.fade_in(extras[i], (1.1 + 0.14 * i) * k, 0.35)
	_shine(card, SLIDE_SECS + 0.9 * k, Color(1, 0.88, 0.5, 0.18) if mine else Color(1, 1, 1, 0.12))
	_glow(card, SLIDE_SECS * 0.6, 0.9, 0.5)
	return _centered(card)


func _celebrate(holder: Control, t: Team) -> void:
	if Fx.is_reduced():
		return
	var card: Control = holder.get_child(0)
	Fx.pop(card, 1.18, 0.6)
	_screen_flash(Color(1, 0.95, 0.75, 0.5), 0.05, 1.1)
	var tw := card.create_tween()
	tw.tween_interval(0.9)
	for i in 5:
		tw.tween_property(card, "modulate", Color(1.25, 1.18, 0.9), 0.35)
		tw.tween_property(card, "modulate", Color.WHITE, 0.35)
	var size_now := get_viewport_rect().size
	var bursts := [[0.2, 0.25], [0.8, 0.25], [0.5, 1.2], [0.15, 2.1], [0.85, 2.1]]
	for b in bursts:
		var one := create_tween()
		one.tween_interval(b[1])
		one.tween_callback(_burst.bind(Vector2(size_now.x * b[0], size_now.y * 0.35), t))


func _burst(at: Vector2, t: Team) -> void:
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.amount = 90
	p.lifetime = 2.4
	p.explosiveness = 0.9
	p.position = at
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
	p.finished.connect(p.queue_free)


## The contract box: a compact panel (crest beside the words and the button) that _dock slides up from the bottom.
func _congrats(t: Team, pick: int) -> Control:
	var p := PanelContainer.new()
	p.name = "Congrats"
	p.add_theme_stylebox_override("panel", UiKit.flat(Color(0.08, 0.07, 0.04, 0.98), 16, 3, UiKit.GOLD))
	p.custom_minimum_size = Vector2(900, 0)
	p.position.y = 100000.0   # off screen until _dock places it
	var m := FrontEnd.margin(HBoxContainer.new(), 24)
	p.add_child(m)
	var h: HBoxContainer = m.get_child(0)
	h.add_theme_constant_override("separation", 26)
	var disc := UiKit.logo_disc(t, 120)
	disc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(disc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	h.add_child(v)
	var t1 := UiKit.display("CONGRATULATIONS!", 40, UiKit.GOLD, true)
	v.add_child(t1)
	var s := season.player
	var t2 := UiKit.label("%s \"%s\" %s, the %s have selected you in %s." % [s.first_name, s.callsign, s.last_name, t.name, _round_text(pick).to_lower().replace("  ·  ", ", ")], 20, UiKit.TEXT)
	t2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(t2)
	var go := UiKit.primary_button("Continue to your contract", on_done, 22)
	go.custom_minimum_size = Vector2(360, 54)
	go.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(go)
	go.call_deferred("grab_focus")
	return p


## After the celebration, the pick card glides up to the top of the stage and the contract box rises from the bottom
## to sit above the ticker, so both are on screen together. If the two would overlap, the card shrinks to fit.
func _dock(card_holder: Control, box: Control) -> void:
	var reduced := Fx.is_reduced()
	await get_tree().process_frame
	await get_tree().process_frame
	if not reduced:
		await get_tree().create_timer(CONGRATS_DELAY).timeout
	if not is_instance_valid(card_holder) or not is_instance_valid(box) or not is_inside_tree():
		return
	var card: Control = card_holder.get_child(0)
	box.reset_size()
	var gap := 18.0
	var top := _stage.global_position.y
	var floor_y := _bar.global_position.y - gap
	var box_y := floor_y - box.size.y
	var r := card.get_global_rect()
	var room := box_y - gap - top
	var k := clampf(room / maxf(r.size.y, 1.0), 0.5, 1.0)
	var dy := top - r.position.y
	var me := get_global_rect().position
	var box_pos := Vector2((size.x - box.size.x) * 0.5, box_y - me.y)
	card.pivot_offset = Vector2(card.size.x * 0.5, 0.0)
	if reduced:
		card_holder.position.y += dy
		card.scale = Vector2(k, k)
		box.position = box_pos
		return
	var up := card_holder.create_tween()
	up.tween_property(card_holder, "position:y", card_holder.position.y + dy, 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	if k < 1.0:
		card.create_tween().tween_property(card, "scale", Vector2(k, k), 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	box.position = Vector2(box_pos.x, size.y + 20.0)
	box.modulate.a = 0.0
	var rise := box.create_tween().set_parallel()
	rise.tween_property(box, "position:y", box_pos.y, 0.75).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.25)
	rise.tween_property(box, "modulate:a", 1.0, 0.35).set_delay(0.25)
	var disc: Control = box.get_child(0).get_child(0).get_child(0)
	Fx.stamp(disc, 0.9, 0.4)
	_glow(box.get_child(0).get_child(0).get_child(1).get_child(0), 1.0, 0.9)


func _over_card() -> Control:
	var t := UiKit.display("THE DRAFT IS OVER", 72, UiKit.MUTED, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_type_on(t, 0.3, 0.7)
	return _centered(t)


func _undrafted_card() -> Control:
	var v := VBoxContainer.new()
	v.name = "Undrafted"
	v.add_theme_constant_override("separation", 16)
	var pc := CenterContainer.new()
	v.add_child(pc)
	var portrait := Portrait.new(season.player, 240, UiKit.BAD)
	pc.add_child(portrait)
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
	Fx.reveal(portrait, 0.2, 0.5)
	Fx.stamp(t, 0.6, 2.4)
	UiKit.fade_in(s, 1.2, 0.5)
	UiKit.fade_in(go, 1.6, 0.4)
	return _centered(v)
