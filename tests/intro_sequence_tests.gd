extends SceneTree
## Launch intros: timeline, skipping, and that tests/headless runs never get an intro.
## Run: godot --headless --path . --script res://tests/intro_sequence_tests.gd

var _fails := 0


func _init() -> void:
	_run.call_deferred()


func _check(c: bool, m: String) -> void:
	if not c:
		_fails += 1
		printerr("  FAIL ", m)


func _run() -> void:
	var i := IntroSequence.new()
	root.add_child(i)
	var fired := [0]
	i.finished.connect(func(): fired[0] += 1)
	i.advance(0.5)
	_check(i.t < IntroSequence.KINESYS_LEN and not i.done, "starts on the Kinesys card")
	i.skip()
	_check(i.t >= IntroSequence.KINESYS_LEN and not i.done, "first skip jumps to the PSL opening")
	i.skip()
	_check(i.done and fired[0] == 1, "second skip finishes")
	i.skip()
	i.advance(100.0)
	_check(fired[0] == 1, "finished fires once")
	var j := IntroSequence.new()
	root.add_child(j)
	for n in int((IntroSequence.KINESYS_LEN + IntroSequence.PSL_LEN) / 0.05) + 5:
		j.advance(0.05)
	_check(j.done, "runs to completion by itself")
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = KEY_A
	var k := IntroSequence.new()
	root.add_child(k)
	k._gui_input(ev)
	_check(k.t >= IntroSequence.KINESYS_LEN, "a key press skips")
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	await process_frame
	_check(not (app.screen is IntroSequence), "test-instantiated app skips the intro")
	_check(FrontEnd.GAME_SHORT == "PSL27", "game is PSL27")
	print("intro tests: %s" % ("PASS" if _fails == 0 else "%d FAIL" % _fails))
	quit(1 if _fails else 0)
