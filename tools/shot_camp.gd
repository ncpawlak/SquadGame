extends SceneTree
## Screenshots of the real camp pages: godot --path . --script res://tools/shot_camp.gd -- out=shots/camp
var out := "shots/camp"
var win := Vector2i(1600, 900)


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := String(a).split("=", true, 1)
		if kv.size() == 2 and kv[0] == "out":
			out = kv[1]
		elif kv.size() == 2 and kv[0] == "size":
			var wh := kv[1].split("x")
			win = Vector2i(int(wh[0]), int(wh[1]))
	_main.call_deferred()


func _main() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(win)
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5: await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	var hub = app.screen
	for i in 20: await process_frame
	var s: Season = hub.season
	var user := s.user_team()
	hub.open("Training Camp", hub.pages.training_camp)
	for i in 20: await process_frame
	await _save("1a_plan_empty")
	# Pick a few by hand, Auto-fit the rest.
	var groups := Camp.focus_groups()
	var n := 0
	for so in user.org():
		if n % 2 == 0:
			s.set_camp_focus(so, groups[n % groups.size()])
		n += 1
	for so in user.org():
		if not s.camp.focus.has(so.id) and Camp.auto_group(user, so) != &"":
			s.camp.set_focus(user, so, Camp.auto_group(user, so))
	hub.pages._camp_refresh()
	for i in 20: await process_frame
	await _save("1_focus_plan")
	hub.pages._confirm_modal(hub.pages._camp_confirm_card(s), "Run Camp", func(): pass)
	for i in 10: await process_frame
	await _save("2_confirm")
	hub.get_node("ConfirmModal").queue_free()
	s.confirm_camp()
	hub.pages._camp_tab = &"report"
	hub.pages._camp_refresh()
	for i in 20: await process_frame
	await _save("3_camp_report")
	# A fabricated breakout so the card can be seen (the real ones come from the scrimmage, phase 3).
	var res: Dictionary = s.camp.result_for(user, user.green_team[0])
	res["dev_up"] = true
	res["dev_to"] = mini(4, int(res["dev_from"]) + 1)
	res["quote"] = "%s stood out in the scrimmage. The staff have raised the development path." % user.green_team[0].short_name()
	res["standout"] = "Most kills  ·  21 (next best 19)"
	hub.pages._camp_refresh()
	for i in 20: await process_frame
	await _save("3b_camp_report_breakout")
	hub.open("Camp Result", func(): return hub.pages.camp_result(user.green_team[0]))
	for i in 20: await process_frame
	await _save("4_player_result")
	# Scrimmage: setup, then a played one with a forced breakout so the card is visible.
	hub.go_back()
	hub.pages._camp_tab = &"scr"
	hub.open("Training Camp", hub.pages.training_camp)
	for i in 20: await process_frame
	await _save("5_scrimmage_setup")
	var sc := Scrimmage.balanced_split(user)
	var m := s.scrimmage_match(sc[0], sc[1])
	var r := m.play()
	var ids: Array = []
	for i in 2:
		for u in r.players_used(i):
			ids.append(u["soldier"])
	ids.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr())
	for id in r.box:
		r.box[id]["kills"] = 2
		r.box[id]["hill_s"] = 0.0
	r.box[ids[8].id]["kills"] = 12
	s.finish_scrimmage(m, r)
	hub.open("Scrimmage Result", hub.pages.scrimmage_result)
	for i in 20: await process_frame
	await _save("6_scrimmage_result")
	quit(0)


func _save(n: String) -> void:
	await RenderingServer.frame_post_draw
	_audit(n)
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, n])
	print("saved ", n)


## Prints every visible control outside the window that is not inside a scroll area (those scroll, so they are fine).
func _audit(n: String) -> void:
	var vp := root.get_visible_rect()
	var bad := 0
	var stack: Array = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is Control and not node.is_visible_in_tree():
			continue
		if node is ScrollContainer:
			# The scroll area itself must fit; its content may be taller.
			var r: Rect2 = node.get_global_rect()
			if r.end.y > vp.end.y + 1 or r.end.x > vp.end.x + 1:
				print("  OVERFLOW[%s] scroll %s %s" % [n, node.name, r])
				bad += 1
			continue
		if node is Control and node.size.x > 0 and node.size.y > 0 and (node is Button or node is Label or node is Range):
			var r2: Rect2 = node.get_global_rect()
			if r2.end.y > vp.end.y + 1 or r2.end.x > vp.end.x + 1 or r2.position.x < -1 or r2.position.y < -1:
				print("  OVERFLOW[%s] %s %s %s" % [n, node.get_class(), node.name, r2])
				bad += 1
		for c in node.get_children():
			stack.append(c)
	# The page itself must never scroll (lists inside it may).
	var hubs := root.find_children("*", "ScrollContainer", true, false).filter(func(c): return c.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED and c.get_child_count() > 0)
	for c: ScrollContainer in hubs:
		var content: Control = c.get_child(0)
		if content.get_combined_minimum_size().y > c.size.y + 1:
			print("  PAGE TOO TALL[%s] needs %d, has %d" % [n, content.get_combined_minimum_size().y, c.size.y])
			bad += 1
	print("  audit %s at %s: %d problems" % [n, vp.size, bad])
