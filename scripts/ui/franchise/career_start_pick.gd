class_name CareerStartPick
extends RefCounted
## Player mode, step 1: where your soldier starts (Backstory). Four large cards: Phenom, Graduated Class, Late Bloomer and
## Walk On, each with its scenario, its draft projection and what it trades. The create screen follows.

const TITLES := {Backstory.PHENOM: "PHENOM", Backstory.BALANCED: "GRADUATED CLASS", Backstory.LATE: "LATE BLOOMER", Backstory.WALKON: "WALK ON"}


## on_back: Callable(). on_done: Callable(story: StringName). `selected` preselects a card (coming back from create).
static func make(on_back: Callable, on_done: Callable, selected: StringName = Backstory.DEFAULT) -> Control:
	var st := {"story": selected if Backstory.DEFS.has(selected) else Backstory.DEFAULT}
	var root := VBoxContainer.new()
	root.name = "CareerStartPick"
	root.add_theme_constant_override("separation", 16)
	var shell := FrontEnd.backdrop_wrap(FrontEnd.margin(root, 40, 28))
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 18)
	root.add_child(head)
	head.add_child(FrontEnd.back_link(on_back))
	head.add_child(FrontEnd.title_block("NEW CAREER  ·  STEP 1 OF 4", "WHERE DO YOU START?", FrontEnd.CAREER, 44))
	root.add_child(UiKit.label("How good is your soldier on day one? You can't change this later.", 18, UiKit.MUTED))
	var row := HBoxContainer.new()
	row.name = "Starts"
	row.add_theme_constant_override("separation", 18)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(row)

	var cards := {}
	var restyle := func():
		for id in cards:
			var on: bool = id == st["story"]
			var c: PanelContainer = cards[id]["panel"]
			c.add_theme_stylebox_override("panel", UiKit.flat(Color(0.12, 0.1, 0.05, 0.92), 14, 3, UiKit.GOLD) if on
				else UiKit.flat(Color(0.06, 0.07, 0.09, 0.82), 14, 1, UiKit.LINE))
			cards[id]["tag"].visible = on
	for id in Backstory.ORDER:
		var card := PanelContainer.new()
		card.name = String(id)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(card)
		var pad := MarginContainer.new()
		for side in ["left", "right", "top", "bottom"]:
			pad.add_theme_constant_override("margin_" + side, 22)
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(pad)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 12)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pad.add_child(v)
		var stars := ""
		for i in Backstory.MAX_START:
			stars += "★" if i < int(Backstory.find(id)["stars"]) else "☆"
		v.add_child(UiKit.label(stars, 34, UiKit.GOLD))
		v.add_child(UiKit.display(TITLES[id], 38, Color.WHITE, true))
		v.add_child(UiKit.label(Backstory.projection(id), 16, FrontEnd.CAREER))
		var sc := UiKit.label(Backstory.scenario(id), 16, UiKit.TEXT)
		sc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sc.custom_minimum_size.x = 260
		v.add_child(sc)
		var sp := Control.new()
		sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(sp)
		for fx in Backstory.effects(id):
			var col := UiKit.TEXT
			if int(fx[1]) > 0:
				col = UiKit.GOOD
			elif int(fx[1]) < 0:
				col = UiKit.BAD
			var l := UiKit.label("• " + String(fx[0]), 15, col)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			v.add_child(l)
		var tag := UiKit.label("SELECTED", 16, UiKit.GOLD)
		v.add_child(tag)
		for c in v.get_children():
			if c is Control:
				c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# A see-through button over the card: click, focus and A/Enter select it; picking the selected card again continues.
		var hit := Button.new()
		hit.name = "Pick"
		hit.flat = true
		hit.focus_mode = Control.FOCUS_ALL
		var empty := StyleBoxEmpty.new()
		for s in ["normal", "pressed", "disabled"]:
			hit.add_theme_stylebox_override(s, empty)
		var glow := UiKit.flat(Color(1, 1, 1, 0.03), 14, 1, Color(1, 1, 1, 0.35))
		hit.add_theme_stylebox_override("hover", glow)
		hit.add_theme_stylebox_override("focus", glow)
		hit.pressed.connect(func():
			if st["story"] == id:
				on_done.call(id)
				return
			st["story"] = id
			restyle.call())
		card.add_child(hit)
		cards[id] = {"panel": card, "tag": tag, "hit": hit}
	restyle.call()

	var foot := HBoxContainer.new()
	root.add_child(foot)
	var hint := FrontEnd.footer([["←→", "Choose"], ["A", "Continue"], ["B", "Back"]])
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(hint)
	var go := UiKit.primary_button("Continue", func(): on_done.call(st["story"]), 22)
	go.name = "Continue"
	go.custom_minimum_size = Vector2(260, 52)
	foot.add_child(go)
	(cards[st["story"]]["hit"] as Button).call_deferred("grab_focus")
	return shell
