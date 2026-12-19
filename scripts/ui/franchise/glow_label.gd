class_name GlowLabel
extends RefCounted
## Label with a soft same-colour halo, for call-outs like unspent skill points.


static func make(text: String, size := 16, color := UiKit.INFO) -> Label:
	var l := UiKit.label(text, size, color)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.add_theme_color_override("font_shadow_color", Color(color, 0.35))
	l.add_theme_constant_override("shadow_outline_size", 5)
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 0)
	return l
