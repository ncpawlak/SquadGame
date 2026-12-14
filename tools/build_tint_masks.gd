extends SceneTree
## Bakes the team-tint masks for worn cloth parts: `<albedo>_tint.png` next to each tinted part's albedo (grey: how much
## of the texel takes the team colour; see part_tint.gdshader). Only parts of a garment are tinted, so the kit keeps
## its look:
##   main (shirts): the solid-coloured panels (low local variation); camo sleeves, collar and trim stay as baked
##   base (trousers): the multicam's green blotches; the tan, cream and brown tones and the knee pads stay as baked
## Run after adding or retexturing a cloth part, then import:
##   godot --headless --path . --script res://tools/build_tint_masks.gd [-- --only <albedo name part>]
##   godot --headless --path . --import

const SIZE := 1024
const SOLID_R := 12          # window radius (px at SIZE) for the local variation of a solid panel
const SOLID_STD := Vector2(0.025, 0.05)   # sRGB luminance std: fully solid below .x, camo above .y
# Multicam green: the multicam's olive is only a little greener than its tan (hue ~0.15-0.2 vs ~0.1-0.15), so the cut
# adapts to each texture: the greenest GREEN_SHARE of its coloured texels (but never below GREEN_MIN_HUE, so a garment
# with no green gets none), fading out past real greens. Saturation and value keep the cream and near-black out.
const GREEN_SHARE := 0.25
## Hard gear (wrist slots) is plain OD, not camo: all of its green is taken.
const GEAR_SHARE := 1.0
const GREEN_MIN_HUE := 0.13
const GREEN_FADE := 0.012
const GREEN_MAX_HUE := Vector2(0.36, 0.42)
const GREEN_SAT := Vector2(0.10, 0.16)
const GREEN_VAL := 0.12


func _init() -> void:
	var only := ""
	var args := OS.get_cmdline_user_args()
	if args.size() >= 2 and args[0] == "--only":
		only = args[1]
	var done := {}
	for p in PartCatalog.all():
		var role := p.tint_role()
		if not role in ["main", "base"] or p.albedo == null:
			continue
		var src := p.albedo.resource_path
		if done.has(src) or (only != "" and not only in src):
			continue
		done[src] = true
		var img := Image.load_from_file(ProjectSettings.globalize_path(src))
		img.convert(Image.FORMAT_RGB8)
		img.resize(SIZE, SIZE, Image.INTERPOLATE_BILINEAR)
		var gear := String(p.slots[0]).begins_with("wrist") if not p.slots.is_empty() else false
		var mask := _green(img, GEAR_SHARE if gear else GREEN_SHARE)
		if role == "main":
			mask = _max(_solid(img), mask)
		var out := mask_path(src)
		mask.save_png(ProjectSettings.globalize_path(out))
		print("%s (%s): %.0f%% tinted -> %s" % [src.get_file(), role, 100.0 * _coverage(img, mask), out])
	quit()


static func mask_path(albedo_path: String) -> String:
	return OutfitAssembler.mask_path(albedo_path)


func _lum(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b


## Solid panels: low luminance std over a (2 SOLID_R + 1)^2 window, via summed-area tables.
func _solid(img: Image) -> Image:
	var n := SIZE
	var s1 := PackedFloat64Array()
	var s2 := PackedFloat64Array()
	s1.resize((n + 1) * (n + 1))
	s2.resize((n + 1) * (n + 1))
	for y in n:
		var r1 := 0.0
		var r2 := 0.0
		for x in n:
			var l := _lum(img.get_pixel(x, y))
			r1 += l
			r2 += l * l
			var i := (y + 1) * (n + 1) + x + 1
			s1[i] = s1[i - n - 1] + r1
			s2[i] = s2[i - n - 1] + r2
	var mask := Image.create(n, n, false, Image.FORMAT_L8)
	for y in n:
		var y0 := maxi(0, y - SOLID_R)
		var y1 := mini(n, y + SOLID_R + 1)
		for x in n:
			var c := img.get_pixel(x, y)
			if c.v < 0.06:
				continue    # unused atlas space
			var x0 := maxi(0, x - SOLID_R)
			var x1 := mini(n, x + SOLID_R + 1)
			var a := float((x1 - x0) * (y1 - y0))
			var m1 := (s1[y1 * (n + 1) + x1] - s1[y0 * (n + 1) + x1] - s1[y1 * (n + 1) + x0] + s1[y0 * (n + 1) + x0]) / a
			var m2 := (s2[y1 * (n + 1) + x1] - s2[y0 * (n + 1) + x1] - s2[y1 * (n + 1) + x0] + s2[y0 * (n + 1) + x0]) / a
			var sd := sqrt(maxf(m2 - m1 * m1, 0.0))
			var w := 1.0 - smoothstep(SOLID_STD.x, SOLID_STD.y, sd)
			mask.set_pixel(x, y, Color(w, w, w))
	return mask


## Multicam green blotches by hue, softened a pixel.
func _green(img: Image, share: float) -> Image:
	var hues := PackedFloat32Array()
	for y in range(0, SIZE, 2):
		for x in range(0, SIZE, 2):
			var c := img.get_pixel(x, y)
			if c.v >= GREEN_VAL and c.s >= GREEN_SAT.x and c.h < GREEN_MAX_HUE.y:
				hues.append(c.h)
	hues.sort()
	var cut := maxf(GREEN_MIN_HUE, hues[mini(int(hues.size() * (1.0 - share)), hues.size() - 1)] if hues.size() > 0 else 1.0)
	var mask := Image.create(SIZE, SIZE, false, Image.FORMAT_L8)
	for y in SIZE:
		for x in SIZE:
			var c := img.get_pixel(x, y)
			var h := c.h
			var w := smoothstep(cut - GREEN_FADE, cut + GREEN_FADE, h) * (1.0 - smoothstep(GREEN_MAX_HUE.x, GREEN_MAX_HUE.y, h))
			w *= smoothstep(GREEN_SAT.x, GREEN_SAT.y, c.s) * smoothstep(GREEN_VAL * 0.7, GREEN_VAL, c.v)
			mask.set_pixel(x, y, Color(w, w, w))
	mask.resize(SIZE / 2, SIZE / 2, Image.INTERPOLATE_BILINEAR)
	mask.resize(SIZE, SIZE, Image.INTERPOLATE_BILINEAR)
	return mask


func _max(a: Image, b: Image) -> Image:
	for y in SIZE:
		for x in SIZE:
			if b.get_pixel(x, y).r > a.get_pixel(x, y).r:
				a.set_pixel(x, y, b.get_pixel(x, y))
	return a


func _coverage(img: Image, mask: Image) -> float:
	var used := 0.0
	var on := 0.0
	for y in range(0, SIZE, 4):
		for x in range(0, SIZE, 4):
			if img.get_pixel(x, y).v >= 0.06:
				used += 1.0
				on += mask.get_pixel(x, y).r
	return on / maxf(used, 1.0)
