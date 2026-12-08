extends SceneTree
## Regenerates tests/fixtures/save_v<VERSION>_franchise.save (a zstd-compressed save of a seeded franchise).
## Only run this when you deliberately start a new save-format version; keep the old fixture so its migration stays tested.
##   godot --headless --path . --script res://tools/make_save_fixture.gd


func _init() -> void:
	var s := Season.new_franchise(4242, 0, 2026)
	var path := "res://tests/fixtures/save_v%d_franchise.save" % SaveSystem.VERSION
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, SaveSystem.COMPRESSION)
	f.store_string(SaveSystem.to_text(s))
	f.close()
	print("wrote %s (%d bytes)" % [path, FileAccess.open(path, FileAccess.READ).get_length()])
	quit(0)
