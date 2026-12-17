class_name PlayerCreate
extends RefCounted
## Player mode, step 2 (#100/#101): the create-a-player screen for the start picked on step 1 (CareerStartPick). Pick a
## face, a name and callsign, an age, a role and an archetype. He stands in the middle in the Combine facility kit
## (SoldierStage: the franchise standby idle) and changes with every pick; the right column shows the start's scenario and
## the highest rating each stat can reach at the combine (Archetypes.ceilings).
## `make` returns the screen; the caller supplies callbacks and reads the choice from the `done` callback.

const PREVIEW_ID := -77
const STAT_GROUPS := [Stats.ACCURACY, Stats.HANDLING, Stats.PHYSICALITY, Stats.MENTALITY, Stats.OBJECTIVE]
const ROLE_ORDER := [Scheme.Role.FRONTMAN, Scheme.Role.CENTER, Scheme.Role.FLEX]
const FACE_GROUPS := ["", "light", "dark", "brown", "asian"]


## taken: lower-cased callsigns already in use. on_back: Callable() (back to the start pick). story: the start (Backstory).
## on_done: Callable(choice: Dictionary) with keys first, last, callsign, head, morph, archetype, age, backstory.
static func make(taken: Dictionary, on_back: Callable, on_done: Callable, story: StringName = Backstory.DEFAULT) -> Control:
	var st := {"role": Scheme.Role.FRONTMAN, "arch": &"", "group": "", "head": "", "morph": 1, "age": PlayerCareer.START_AGE,
		"story": story if Backstory.DEFS.has(story) else Backstory.DEFAULT}
	st["arch"] = StringName(Archetypes.for_role(st["role"])[0]["id"])
	var heads: Array = FaceSpec.db().get("heads", {}).keys()
	heads.sort()
	if not heads.is_empty():
		st["head"] = heads[0]

	var root := VBoxContainer.new()
	root.name = "PlayerCreate"
	root.add_theme_constant_override("separation", 8)
	var shell := FrontEnd.backdrop_wrap(FrontEnd.margin(root, 32, 22))
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 18)
	root.add_child(head)
	head.add_child(FrontEnd.back_link(on_back))
	var tb := FrontEnd.title_block("NEW CAREER  ·  STEP 2 OF 4", "CREATE YOUR SOLDIER", FrontEnd.CAREER, 44)
	tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tb)
	head.add_child(_start_chip(st["story"], on_back))

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)
	var w := {}
	cols.add_child(_identity_panel(w))
	cols.add_child(_stage_column(w))
	cols.add_child(_info_panel(w, st["story"]))

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 14)
	root.add_child(foot)
	var err := UiKit.label("", 14, UiKit.BAD)
	err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	err.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(err)
	var go := UiKit.primary_button("To the Combine", func(): pass, 22)
	go.name = "Continue"
	go.custom_minimum_size = Vector2(280, 52)
	foot.add_child(go)

	var fns := {}
	fns["preview"] = func():
		for c in w["pic"].get_children():
			c.queue_free()
		if st["head"] == "":
			return
		var temp := PlayerCareer.create_soldier(PREVIEW_ID, "Preview", "Soldier", "Preview", st["head"], st["morph"], st["arch"], st["age"], st["story"])
		Portrait.drop_cached_mesh(PREVIEW_ID)
		w["pic"].add_child(Portrait.new(temp, 150, UiKit.ACCENT))
		(w["stage"] as SoldierStage).wear_facility_kit(temp)
	fns["age"] = func():
		w["age_label"].text = str(st["age"])
		_fill_ceilings(w["ceil_box"], w["blurb"], st["arch"], st["age"])
		fns["preview"].call()
	fns["heads"] = func():
		for c in w["grid"].get_children():
			c.queue_free()
		for hid in heads:
			if st["group"] != "" and FaceSpec.db()["heads"][hid]["group"] != st["group"]:
				continue
			w["grid"].add_child(_face_button(hid, hid == st["head"], func():
				st["head"] = hid
				fns["heads"].call()
				fns["preview"].call()))
	fns["archs"] = func():
		for c in w["archs"].get_children():
			c.queue_free()
		for a in Archetypes.for_role(st["role"]):
			var id := StringName(a["id"])
			w["archs"].add_child(FrontEnd.pick(String(a["name"]), id == st["arch"], func():
				st["arch"] = id
				fns["archs"].call()
				_fill_ceilings(w["ceil_box"], w["blurb"], st["arch"], st["age"])
				fns["preview"].call(), 16))
	fns["roles"] = func():
		for c in w["roles"].get_children():
			c.queue_free()
		for r in ROLE_ORDER:
			var role: Scheme.Role = r
			w["roles"].add_child(FrontEnd.pick(String(Scheme.ROLE_NAMES[role]), role == st["role"], func():
				st["role"] = role
				st["arch"] = StringName(Archetypes.for_role(role)[0]["id"])
				fns["roles"].call()
				fns["archs"].call()
				_fill_ceilings(w["ceil_box"], w["blurb"], st["arch"], st["age"])
				fns["preview"].call(), 20))
	fns["filters"] = func():
		for c in w["filters"].get_children():
			c.queue_free()
		for g in FACE_GROUPS:
			w["filters"].add_child(FrontEnd.pick("All" if g == "" else String(g).capitalize(), g == st["group"], func():
				st["group"] = g
				fns["filters"].call()
				fns["heads"].call(), 13))
	w["face_head"].add_child(FrontEnd.pick("Reroll", false, func():
		st["morph"] += 1
		fns["preview"].call(), 13))
	w["age_row"].add_child(FrontEnd.pick("-", false, func():
		st["age"] = maxi(Archetypes.AGE_MIN, st["age"] - 1)
		fns["age"].call(), 24))
	w["age_row"].add_child(w["age_label"])
	w["age_row"].add_child(FrontEnd.pick("+", false, func():
		st["age"] = mini(Archetypes.AGE_MAX, st["age"] + 1)
		fns["age"].call(), 24))

	go.pressed.connect(func():
		var first: LineEdit = w["first"]
		var last: LineEdit = w["last"]
		var call: LineEdit = w["call"]
		var msg := PlayerCareer.problem(first.text, last.text, call.text, st["head"], st["arch"])
		if msg == "" and taken.has(PlayerCareer.clean(call.text, PlayerCareer.MAX_CALLSIGN).to_lower()):
			msg = "That callsign is already taken in the league."
		err.text = msg
		if msg == "":
			on_done.call({"first": PlayerCareer.clean(first.text, PlayerCareer.MAX_NAME),
				"last": PlayerCareer.clean(last.text, PlayerCareer.MAX_NAME),
				"callsign": PlayerCareer.clean(call.text, PlayerCareer.MAX_CALLSIGN),
				"head": st["head"], "morph": st["morph"], "archetype": st["arch"], "age": st["age"], "backstory": st["story"]}))

	fns["roles"].call()
	fns["archs"].call()
	fns["filters"].call()
	fns["heads"].call()
	fns["age"].call()
	return shell


## The header's reminder of the start picked on step 1, with a link back to change it.
static func _start_chip(story: StringName, on_change: Callable) -> Control:
	var box := HBoxContainer.new()
	box.name = "Start"
	box.add_theme_constant_override("separation", 8)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var stars := ""
	for i in Backstory.MAX_START:
		stars += "★" if i < int(Backstory.find(story)["stars"]) else "☆"
	box.add_child(FrontEnd.chip("START: %s  %s" % [CareerStartPick.TITLES.get(story, Backstory.story_name(story).to_upper()), stars], UiKit.GOLD))
	var change := FrontEnd.pick("Change", false, on_change, 15)
	change.name = "ChangeStart"
	box.add_child(change)
	return box


## Left column: the 2D portrait, name, callsign and age, and the face picker.
static func _identity_panel(w: Dictionary) -> Control:
	var left := FrontEnd.glass(16)
	left.custom_minimum_size.x = 360
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	left.add_child(lv)
	var pic := CenterContainer.new()
	pic.custom_minimum_size.y = 150
	lv.add_child(pic)
	w["pic"] = pic
	w["first"] = _field(lv, "First name", PlayerCareer.MAX_NAME, "e.g. Ada")
	w["last"] = _field(lv, "Last name", PlayerCareer.MAX_NAME, "e.g. Stone")
	w["call"] = _field(lv, "Callsign", PlayerCareer.MAX_CALLSIGN, "up to %d characters" % PlayerCareer.MAX_CALLSIGN)
	lv.add_child(UiKit.label("Age  (%d-%d)" % [Archetypes.AGE_MIN, Archetypes.AGE_MAX], 14, UiKit.MUTED))
	var age_row := HBoxContainer.new()
	age_row.add_theme_constant_override("separation", 10)
	lv.add_child(age_row)
	w["age_row"] = age_row
	var age_label := UiKit.display(str(PlayerCareer.START_AGE), 28, Color.WHITE, true)
	age_label.custom_minimum_size.x = 50
	age_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	w["age_label"] = age_label
	var face_head := HBoxContainer.new()
	lv.add_child(face_head)
	var face_title := UiKit.display("FACE", 20, FrontEnd.CAREER, true)
	face_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	face_head.add_child(face_title)
	w["face_head"] = face_head
	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 0)
	lv.add_child(filters)
	w["filters"] = filters
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(scroll)
	var grid := GridContainer.new()
	grid.name = "Faces"
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	scroll.add_child(grid)
	w["grid"] = grid
	return left


## Middle column: him in the facility kit on his standby idle; drag to turn.
static func _stage_column(w: Dictionary) -> Control:
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_stretch_ratio = 0.9
	var stage := SoldierStage.make(null, null, Vector2(320, 520))
	stage.name = "Stage"
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_child(stage)
	w["stage"] = stage
	var cap := UiKit.label("Facility kit  ·  drag to turn", 14, UiKit.MUTED)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(cap)
	return mid


## Right column: role and archetype, the start's scenario and effects, and the combine ceilings.
static func _info_panel(w: Dictionary, story: StringName) -> Control:
	var right := FrontEnd.glass(16)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	right.add_child(rv)
	rv.add_child(UiKit.display("ARCHETYPE", 22, FrontEnd.CAREER, true))
	var roles := HBoxContainer.new()
	roles.add_theme_constant_override("separation", 8)
	rv.add_child(roles)
	w["roles"] = roles
	var archs := HFlowContainer.new()
	archs.name = "Archetypes"
	archs.add_theme_constant_override("h_separation", 8)
	archs.add_theme_constant_override("v_separation", 8)
	rv.add_child(archs)
	w["archs"] = archs
	var blurb := UiKit.label("", 15, UiKit.TEXT)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(blurb)
	w["blurb"] = blurb
	rv.add_child(UiKit.display("YOUR START", 22, FrontEnd.CAREER, true))
	var sv := UiKit.label(Backstory.scenario(story), 15, UiKit.TEXT)
	sv.name = "Scenario"
	sv.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(sv)
	for fx in Backstory.effects(story):
		var col := UiKit.TEXT
		if int(fx[1]) > 0:
			col = UiKit.GOOD
		elif int(fx[1]) < 0:
			col = UiKit.BAD
		rv.add_child(UiKit.label("• " + String(fx[0]), 14, col))
	rv.add_child(UiKit.display("COMBINE CEILINGS", 22, FrontEnd.CAREER, true))
	var ceil_box := VBoxContainer.new()
	ceil_box.add_theme_constant_override("separation", 4)
	ceil_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(ceil_box)
	w["ceil_box"] = ceil_box
	return right


## The archetype blurb and one row per stat group of the highest rating each stat can reach at the combine.
static func _fill_ceilings(box: Control, blurb: Label, arch: StringName, age: int) -> void:
	for c in box.get_children():
		c.queue_free()
	var a := Archetypes.find(arch)
	blurb.text = String(a.get("blurb", ""))
	var cc := Archetypes.ceilings(arch, age)
	var ups: Dictionary = a.get("up", {})
	var downs: Dictionary = a.get("down", {})
	for g in STAT_GROUPS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var gl := UiKit.label(String(Stats.GROUP_LABELS[g]), 14, UiKit.MUTED)
		gl.custom_minimum_size.x = 92
		row.add_child(gl)
		for stat in Stats.GROUPS[g]:
			var key := String(stat)
			var col := UiKit.TEXT
			if ups.has(key):
				col = UiKit.GOOD
			elif downs.has(key):
				col = UiKit.BAD
			var cell := UiKit.label("%s %d" % [Stats.ABBREV[stat], cc[stat]], 15, col)
			cell.custom_minimum_size.x = 72
			cell.tooltip_text = "%s: the highest this can reach at the combine" % Stats.LABELS[stat]
			cell.mouse_filter = Control.MOUSE_FILTER_PASS
			row.add_child(cell)
		box.add_child(row)


static func _face_button(hid: String, selected: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(70, 84)
	b.clip_contents = true
	var tex := TextureRect.new()
	tex.texture = load(FaceSpec.HEADS_DIR + hid + ".webp")
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 3)
	b.add_child(tex)
	UiKit.style_button(b, UiKit.PANEL_HI, UiKit.ACCENT if selected else Color.TRANSPARENT, 6)
	b.pressed.connect(cb)
	return b


static func _field(parent: Control, caption: String, limit: int, placeholder := "") -> LineEdit:
	parent.add_child(UiKit.label(caption, 14, UiKit.MUTED))
	var e := LineEdit.new()
	e.max_length = limit
	FrontEnd.style_input(e, placeholder)
	parent.add_child(e)
	return e
