class_name ProceduralProps
extends RefCounted
## The game's own hand-built prop set (no third-party assets). Each group file registers its kinds; this file only
## lists the groups. Turn on with `Arena3D.prop_library = ProceduralProps.library()`.


static func library() -> PropLibrary:
	var lib := PropLibrary.new()
	PropsStructures.register(lib)
	PropsVehicles.register(lib)
	PropsCover.register(lib)
	PropsNature.register(lib)
	return lib
