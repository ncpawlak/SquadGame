class_name CareerCombineScreen
extends Control
## Career step 3: the Combine, walked in the 3D Combine Center (CombineCenter) as the soldier just created. The app's
## opaque backdrop is hidden while the facility shows. Checking out at the desk sims any untried drills, then `on_done`
## locks the Combine in (the results and the draft follow).

var season: Season
var center: CombineCenter
var _on_done: Callable
var _hidden: Array[CanvasItem] = []


static func make(s: Season, on_done: Callable) -> CareerCombineScreen:
	var c := CareerCombineScreen.new()
	c.season = s
	c._on_done = on_done
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _ready() -> void:
	PilotInput.apply(season.settings)
	center = CombineCenter.new()
	center.soldier = season.player
	center.combine = season.player_combine
	center.seed_value = absi(hash("%d:%s" % [season.player.id, season.player.callsign])) % 1000000
	center.left.connect(func(_simmed: Array) -> void: _finish())
	add_child(center)
	_hide_backdrops.call_deferred()


## The app's full-screen colour rectangles would hide the 3D scene behind them.
func _hide_backdrops() -> void:
	if get_parent() == null:
		return
	for c in get_parent().get_children():
		if c is ColorRect and (c as ColorRect).visible:
			(c as ColorRect).visible = false
			_hidden.append(c)


func _exit_tree() -> void:
	for c in _hidden:
		if is_instance_valid(c):
			c.visible = true
	_hidden.clear()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _finish() -> void:
	if _on_done.is_valid():
		_on_done.call_deferred()
