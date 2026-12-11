extends "res://tools/fit_accessory.gd"
## Facial hair for every fitted head (face slot, tag "head"), from Meshy outputs made on head H2:
##   godot --headless --path . --script res://tools/fit_facial_hair.gd -- <h2 albedo.png> <stubble.png> <moustache.png>
##       <short.png> <boxed.png> <bearded bust.fbx>
## The four .png are H2 retextured ("keep original UV") with a beard drawn on; the .fbx is a separate bust with a sculpted
## full beard. Each style becomes a lower_face part (tag "beard", requires a head) with one shell per head:
##   decals (stubble, moustache, short, boxed, goatee): where the retexture is darker than H2's own albedo, in the lower
##     face, as a mask in H2's UVs; carried to each head by aligning the faces (nose tips, cheek widths) and casting each
##     head vertex along its normal onto H2. The goatee is the boxed beard's middle (mouth and chin).
##   full: each head's lower-face skin pushed out to the bust's beard surface (cast the same way), so the beard always
##     sits on that head's own jaw; its alpha is the bust's hair (dark texels).
## A shell is the head's triangles under its mask, offset along the normals (SHELL_OFF, plus the beard's depth for full),
## sharing the head's skinning and "under" squeezes. Masks go to lower_face/beard_mask_<head>_a.png (stubble,
## moustache, short) and _b.png (boxed, goatee, full), sampled in the head's UVs; part meta "chan" / "tex" pick the
## channel. Run --import afterwards so the masks load.

const R := 1024
const OUT := "res://assets/characters/parts/lower_face/"
const VOX := 0.001
const SHELL_OFF := 0.001
const MAX_DEPTH := 0.06
const STYLES := [
	["beard_stubble", "Stubble", "a", Vector3(1, 0, 0), 0.45],
	["beard_mustache", "Moustache", "a", Vector3(0, 1, 0), 0.95],
	["beard_short", "Short beard", "a", Vector3(0, 0, 1), 0.8],
	["beard_boxed", "Boxed beard", "b", Vector3(1, 0, 0), 0.92],
	["beard_goatee", "Goatee", "b", Vector3(0, 1, 0), 0.92],
	["beard_full", "Full beard", "b", Vector3(0, 0, 1), 1.0],
]
## Darkness (1 - retexture / H2, gain-matched) mapped to mask 0..1, per decal style.
const DARK := [Vector2(0.05, 0.35), Vector2(0.1, 0.45), Vector2(0.1, 0.45), Vector2(0.1, 0.45)]
## Bust hair: linear luminance below the first is hair, above the second skin.
const HAIR_LUM := Vector2(0.08, 0.22)
## A shell keeps the head's triangles where its mask passes this.
const KEEP := 0.03

var lut := PackedFloat32Array()
var dbg := ""


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 6:
		printerr("usage: -- <h2 albedo.png> <stubble.png> <moustache.png> <short.png> <boxed.png> <bust.fbx>")
		quit(1)
		return
	for v in 256:
		lut.append(Color(v / 255.0, 0, 0).srgb_to_linear().r)
	dbg = OS.get_environment("TEMP").replace("\\", "/") + "/fh/dbg/"
	DirAccess.make_dir_recursive_absolute(dbg)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var heads: Array[SoldierPart] = []
	for p in PartCatalog.for_slot(&"face"):
		if "head" in p.tags and p.mesh != null:
			heads.append(p)
	heads.sort_custom(func(a, b): return a.id < b.id)
	var h2 := PartCatalog.get_part(&"head_h2")
	if h2 == null:
		printerr("no head_h2")
		quit(1)
		return
	# --- H2's decal masks ---
	var hm := _mesh_data(h2.mesh)
	var hl := _landmarks(hm["pos"], Vector2(0.71, 0.8))
	print("H2 landmarks ", hl)
	var hr := _raster(hm, func(_t): return true)
	var lum_ref := _lum_image(args[0])
	var chans: Array[PackedFloat32Array] = []
	for k in 4:
		chans.append(_decal(hr, hl, lum_ref, _lum_image(args[1 + k]), DARK[k]))
	chans.append(_goatee(hr, chans[3]))
	for k in 5:
		_save_dbg(hr, chans[k], "h2_%d" % k)
	var ref_h2 := _voxels(hr["pos"], chans, func(i): return _region(hr["pos"][i], hl) > 0.0)
	# --- the bust's hair ---
	o_mat = _load_garment(args[5].replace("\\", "/"))
	_load_body()
	_place_bust()
	var bm := {"pos": sv, "nrm": sn, "uv": suv, "idx": sidx}
	var bl := _landmarks(sv, Vector2(0.735, 0.8))
	print("bust landmarks ", bl)
	var br := _raster(bm, func(_t): return true)
	var img := o_mat.albedo_texture.get_image()
	if img.is_compressed():
		img.decompress()
	var blum := _lum_of(img)
	var hair := PackedFloat32Array()
	hair.resize(br["pos"].size())
	for i in hair.size():
		hair[i] = 1.0 - smoothstep(HAIR_LUM.x, HAIR_LUM.y, blum[br["texel"][i]])
	_save_dbg(br, hair, "bust_hair")
	var ref_bust := _voxels(br["pos"], [hair], func(i): return _region(br["pos"][i], bl, true) > 0.0)
	# --- per head ---
	var variants := []
	for s in STYLES:
		variants.append({})
	for p in heads:
		var res := _fit_head_hair(p, ref_h2, hl, ref_bust, bl)
		for k in STYLES.size():
			variants[k][String(p.id)] = res[k]
	for k in STYLES.size():
		_write_style(k, variants[k])
	quit()


# --- mesh / image access ----------------------------------------------------------------------------------------

func _mesh_data(m: ArrayMesh) -> Dictionary:
	var a := m.surface_get_arrays(0)
	return {"pos": a[Mesh.ARRAY_VERTEX], "nrm": a[Mesh.ARRAY_NORMAL], "uv": a[Mesh.ARRAY_TEX_UV],
		"idx": a[Mesh.ARRAY_INDEX], "bones": a[Mesh.ARRAY_BONES], "weights": a[Mesh.ARRAY_WEIGHTS]}


func _lum_image(path: String) -> PackedFloat32Array:
	var img := Image.load_from_file(path)
	if img == null:
		printerr("cannot load ", path)
		quit(1)
	return _lum_of(img)


## Linear luminance at R x R.
func _lum_of(img: Image) -> PackedFloat32Array:
	img.convert(Image.FORMAT_RGB8)
	img.resize(R, R, Image.INTERPOLATE_LANCZOS)
	var d := img.get_data()
	var out := PackedFloat32Array()
	out.resize(R * R)
	for i in R * R:
		out[i] = 0.2126 * lut[d[i * 3]] + 0.7152 * lut[d[i * 3 + 1]] + 0.0722 * lut[d[i * 3 + 2]]
	return out


## Every texel (centre) inside a triangle `take` accepts, in UV space at R x R: texel index, triangle, barycentrics, and
## the interpolated position and normal.
func _raster(m: Dictionary, take: Callable) -> Dictionary:
	var pos: PackedVector3Array = m["pos"]
	var nrm: PackedVector3Array = m["nrm"]
	var uv: PackedVector2Array = m["uv"]
	var idx: PackedInt32Array = m["idx"]
	var owner := PackedInt32Array()
	owner.resize(R * R)
	owner.fill(-1)
	var tex := PackedInt32Array()
	var tri := PackedInt32Array()
	var bar := PackedVector3Array()
	var tp := PackedVector3Array()
	var tn := PackedVector3Array()
	for t in idx.size() / 3:
		if not take.call(t):
			continue
		var i0 := idx[t * 3]
		var i1 := idx[t * 3 + 1]
		var i2 := idx[t * 3 + 2]
		var a := uv[i0] * R
		var b := uv[i1] * R
		var c := uv[i2] * R
		var den := (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
		if absf(den) < 1e-9:
			continue
		var x0 := maxi(0, floori(minf(a.x, minf(b.x, c.x))))
		var x1 := mini(R - 1, ceili(maxf(a.x, maxf(b.x, c.x))))
		var y0 := maxi(0, floori(minf(a.y, minf(b.y, c.y))))
		var y1 := mini(R - 1, ceili(maxf(a.y, maxf(b.y, c.y))))
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var k := y * R + x
				if owner[k] >= 0:
					continue
				var px := x + 0.5
				var py := y + 0.5
				var l0 := ((b.y - c.y) * (px - c.x) + (c.x - b.x) * (py - c.y)) / den
				var l1 := ((c.y - a.y) * (px - c.x) + (a.x - c.x) * (py - c.y)) / den
				var l2 := 1.0 - l0 - l1
				if l0 < 0.0 or l1 < 0.0 or l2 < 0.0:
					continue
				owner[k] = tex.size()
				tex.append(k)
				tri.append(t)
				bar.append(Vector3(l0, l1, l2))
				tp.append(pos[i0] * l0 + pos[i1] * l1 + pos[i2] * l2)
				tn.append((nrm[i0] * l0 + nrm[i1] * l1 + nrm[i2] * l2).normalized())
	print("raster: %d texels" % tex.size())
	return {"texel": tex, "tri": tri, "bary": bar, "pos": tp, "nrm": tn, "owner": owner}


# --- faces --------------------------------------------------------------------------------------------------------

## Nose tip (the most forward midline point with y in `band`) and the face's half-width just under the eyes, in front of
## the ears.
func _landmarks(pos: PackedVector3Array, band: Vector2) -> Dictionary:
	var nt := Vector3(0, 0, -INF)
	for p in pos:
		if absf(p.x) < 0.006 and p.y > band.x and p.y < band.y and p.z > nt.z:
			nt = p
	var w := 0.0
	for p in pos:
		if absf(p.y - (nt.y + 0.02)) < 0.004 and p.z > nt.z - 0.08:
			w = maxf(w, absf(p.x))
	return {"ny": nt.y, "nz": nt.z, "w": w}


## A point of a face with landmarks `from` where it would be on the face with `to`.
static func _map(p: Vector3, from: Dictionary, to: Dictionary) -> Vector3:
	return Vector3(p.x * to["w"] / from["w"], p.y - from["ny"] + to["ny"], p.z - from["nz"] + to["nz"])


## Where facial hair may be (0..1): below the cheekbones and in front of the ears, the sideburns up to the ear's top, the
## underside of the jaw; not the nose, eyes or scalp. `wide` (the bust) lets a big beard further down and back.
static func _region(p: Vector3, l: Dictionary, wide := false) -> float:
	var dy := p.y - float(l["ny"])
	var w := 1.0 - smoothstep(0.02, 0.035, dy)
	var under := clampf((-dy - 0.06) / 0.03, 0.0, 1.0)
	var zmin := lerpf(-0.005, -0.04 if wide else -0.03, under)
	w *= smoothstep(zmin - 0.01, zmin, p.z)
	if dy > -0.008:
		w *= smoothstep(0.048, 0.062, absf(p.x))
	if not wide:
		w *= smoothstep(-0.14, -0.125, dy)
	return w


## H2's darkness under retexture `lt` against its own `lr`: gain-matched on the skin between the nose tip and the brow,
## mapped through `ramp`, limited to the region.
func _decal(r: Dictionary, l: Dictionary, lr: PackedFloat32Array, lt: PackedFloat32Array, ramp: Vector2) -> PackedFloat32Array:
	var pos: PackedVector3Array = r["pos"]
	var tex: PackedInt32Array = r["texel"]
	var ratios := PackedFloat32Array()
	for i in pos.size():
		var dy := pos[i].y - float(l["ny"])
		if dy > -0.005 and dy < 0.05 and absf(pos[i].x) < 0.05 and lr[tex[i]] > 0.03 and _region(pos[i], l) <= 0.0:
			ratios.append(lt[tex[i]] / lr[tex[i]])
	ratios.sort()
	var g := ratios[ratios.size() / 2] if not ratios.is_empty() else 1.0
	var out := PackedFloat32Array()
	out.resize(pos.size())
	for i in pos.size():
		var w := _region(pos[i], l)
		if w <= 0.0 or lr[tex[i]] <= 0.002:
			continue
		var d := 1.0 - lt[tex[i]] / (g * lr[tex[i]])
		out[i] = smoothstep(ramp.x, ramp.y, d) * w
	print("decal: gain %.3f over %d texels" % [g, ratios.size()])
	return out


## The boxed beard round the mouth and chin.
func _goatee(r: Dictionary, boxed: PackedFloat32Array) -> PackedFloat32Array:
	var pos: PackedVector3Array = r["pos"]
	var out := PackedFloat32Array()
	out.resize(pos.size())
	for i in pos.size():
		out[i] = boxed[i] * (1.0 - smoothstep(0.024, 0.034, absf(pos[i].x))) * smoothstep(-0.01, 0.02, pos[i].z)
	return out


## Mean channel values per VOX voxel of the points `take` accepts.
func _voxels(pos: PackedVector3Array, chans: Array, take: Callable) -> Dictionary:
	var sums := {}
	for i in pos.size():
		if not take.call(i):
			continue
		var k := Vector3i((pos[i] / VOX).floor())
		var s: PackedFloat32Array = sums.get(k, PackedFloat32Array())
		if s.is_empty():
			s.resize(chans.size() + 1)
		for c in chans.size():
			s[c] += chans[c][i]
		s[chans.size()] += 1.0
		sums[k] = s
	for k in sums:
		var s: PackedFloat32Array = sums[k]
		var n := s[s.size() - 1]
		s.resize(s.size() - 1)
		for c in s.size():
			s[c] /= n
		sums[k] = s
	print("voxels: %d" % sums.size())
	return sums


## Along o + n t (t in [t0, t1]): the first t whose voxel is in `vox` (nearest to 0 when `nearest`), or NAN.
static func _cast(vox: Dictionary, o: Vector3, n: Vector3, t0: float, t1: float, nearest: bool) -> float:
	var step := VOX * 0.4
	if nearest:
		var t := 0.0
		while t <= maxf(-t0, t1):
			for s in [t, -t]:
				if s >= t0 and s <= t1 and vox.has(Vector3i(((o + n * s) / VOX).floor())):
					return s
			t += step
		return NAN
	var t := t0
	while t <= t1:
		if vox.has(Vector3i(((o + n * t) / VOX).floor())):
			return t
		t += step
	return NAN


## The voxel at q, or the nearest of its neighbours.
static func _sample(vox: Dictionary, q: Vector3) -> PackedFloat32Array:
	var c := Vector3i((q / VOX).floor())
	if vox.has(c):
		return vox[c]
	var best := PackedFloat32Array()
	var bd := INF
	for x in [-1, 0, 1]:
		for y in [-1, 0, 1]:
			for z in [-1, 0, 1]:
				var k := c + Vector3i(x, y, z)
				if vox.has(k):
					var d := (Vector3(k) + Vector3(0.5, 0.5, 0.5)).distance_squared_to(q / VOX)
					if d < bd:
						bd = d
						best = vox[k]
	return best


# --- per head -----------------------------------------------------------------------------------------------------

## The six styles' shells (ArrayMesh, mask meta set) for head part `p`.
func _fit_head_hair(p: SoldierPart, ref_h2: Dictionary, hl: Dictionary, ref_bust: Dictionary, bl: Dictionary) -> Array:
	var m := _mesh_data(p.mesh)
	var pos: PackedVector3Array = m["pos"]
	var nrm: PackedVector3Array = m["nrm"]
	var idx: PackedInt32Array = m["idx"]
	var l := _landmarks(pos, Vector2(0.71, 0.8))
	var nv := pos.size()
	# Welded neighbours (UV seams split vertices), for smoothing.
	var wid := PackedInt32Array()
	wid.resize(nv)
	var seen := {}
	for i in nv:
		var key := Vector3i((pos[i] * 20000.0).round())
		if not seen.has(key):
			seen[key] = i
		wid[i] = seen[key]
	var nb := {}
	for t in idx.size() / 3:
		for j in 3:
			var a := wid[idx[t * 3 + j]]
			var b := wid[idx[t * 3 + (j + 1) % 3]]
			if not nb.has(a):
				nb[a] = {}
			if not nb.has(b):
				nb[b] = {}
			nb[a][b] = true
			nb[b][a] = true
	# Per vertex: the offset onto H2 (decals) and onto the bust's beard (full) along the normal.
	var reg := PackedFloat32Array()
	reg.resize(nv)
	var t_h2 := PackedFloat32Array()
	t_h2.resize(nv)
	var depth := PackedFloat32Array()
	depth.resize(nv)
	for i in nv:
		if wid[i] != i:
			continue
		reg[i] = maxf(_region(pos[i], l), _region(pos[i], l, true))
		if reg[i] <= 0.0:
			continue
		var t := _cast(ref_h2, _map(pos[i], l, hl), nrm[i], -0.02, 0.02, true)
		t_h2[i] = 0.0 if is_nan(t) else t
		var q := _map(pos[i], l, bl)
		var tb := _cast(ref_bust, q, nrm[i], -0.015, MAX_DEPTH, false)
		if not is_nan(tb):
			var s := _sample(ref_bust, q + nrm[i] * tb)
			var h := s[0] if not s.is_empty() else 0.0
			depth[i] = clampf(tb, 0.0, MAX_DEPTH) * smoothstep(0.3, 0.8, h)
	for it in 6:
		var nd := depth.duplicate()
		var nt := t_h2.duplicate()
		for i in nv:
			if wid[i] != i or reg[i] <= 0.0:
				continue
			var sd := 0.0
			var st := 0.0
			var n := 0
			for j in nb.get(i, {}):
				sd += depth[j]
				st += t_h2[j]
				n += 1
			if n > 0:
				nd[i] = 0.5 * depth[i] + 0.5 * sd / n
				nt[i] = 0.5 * t_h2[i] + 0.5 * st / n
		depth = nd
		t_h2 = nt
	for i in nv:
		depth[i] = depth[wid[i]]
		t_h2[i] = t_h2[wid[i]]
		reg[i] = reg[wid[i]]
	# Per texel: the six channels.
	var r := _raster(m, func(t): return reg[idx[t * 3]] > 0.0 or reg[idx[t * 3 + 1]] > 0.0 or reg[idx[t * 3 + 2]] > 0.0)
	var tp: PackedVector3Array = r["pos"]
	var tn: PackedVector3Array = r["nrm"]
	var chans: Array[PackedFloat32Array] = []
	for c in 6:
		var a := PackedFloat32Array()
		a.resize(tp.size())
		chans.append(a)
	for i in tp.size():
		var t: int = r["tri"][i]
		var bc: Vector3 = r["bary"][i]
		var i0 := idx[t * 3]
		var i1 := idx[t * 3 + 1]
		var i2 := idx[t * 3 + 2]
		var w := _region(tp[i], l)
		if w > 0.0:
			var th := t_h2[i0] * bc.x + t_h2[i1] * bc.y + t_h2[i2] * bc.z
			var s := _sample(ref_h2, _map(tp[i], l, hl) + tn[i] * th)
			if not s.is_empty():
				for c in 5:
					chans[c][i] = s[c] * w
		var wf := _region(tp[i], l, true)
		var d := depth[i0] * bc.x + depth[i1] * bc.y + depth[i2] * bc.z
		chans[5][i] = maxf(smoothstep(0.002, 0.009, d) * wf, chans[3][i])
	var hid := String(p.id).trim_prefix("head_")
	var imgs := [_mask_image(r, chans.slice(0, 3)), _mask_image(r, chans.slice(3, 6))]
	var paths := []
	for j in 2:
		var path := OUT + "beard_mask_%s_%s.png" % [hid, "ab"[j]]
		(imgs[j] as Image).save_png(ProjectSettings.globalize_path(path))
		paths.append(path)
	# Shells.
	var under: Dictionary = p.mesh.get_meta("under", {})
	var out := []
	for k in STYLES.size():
		var img: Image = imgs[0 if k < 3 else 1]
		var ch: int = k % 3
		var keep := PackedInt32Array()
		var uv: PackedVector2Array = m["uv"]
		var tmax := {}
		for i in tp.size():
			if chans[k][i] > KEEP:
				tmax[r["tri"][i]] = true
		for t in idx.size() / 3:
			var on: bool = tmax.has(t)
			if not on:
				for j in 3:
					var u := uv[idx[t * 3 + j]]
					if img.get_pixel(clampi(int(u.x * R), 0, R - 1), clampi(int(u.y * R), 0, R - 1))[ch] > KEEP:
						on = true
			if on:
				keep.append_array([idx[t * 3], idx[t * 3 + 1], idx[t * 3 + 2]])
		var off := PackedFloat32Array()
		off.resize(nv)
		for i in nv:
			off[i] = SHELL_OFF + (depth[i] if k == 5 else 0.0)
		out.append(_shell(m, keep, off, k == 5, under, wid, paths[0 if k < 3 else 1]))
		print("%s %s: %d tris" % [p.id, STYLES[k][0], keep.size() / 3])
	return out


## R x R RGB8 image of three channels over the rasterised texels, dilated 4 texels past their edges.
func _mask_image(r: Dictionary, chans: Array) -> Image:
	var data := PackedByteArray()
	data.resize(R * R * 3)
	var tex: PackedInt32Array = r["texel"]
	var filled := PackedByteArray()
	filled.resize(R * R)
	var front := PackedInt32Array()
	for i in tex.size():
		var any := false
		for c in 3:
			var v := clampi(roundi(chans[c][i] * 255.0), 0, 255)
			data[tex[i] * 3 + c] = v
			any = any or v > 0
		filled[tex[i]] = 1
		if any:
			front.append(tex[i])
	for it in 4:
		var nf := PackedInt32Array()
		for k in front:
			var x := k % R
			var y := k / R
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var xx: int = x + d.x
				var yy: int = y + d.y
				if xx < 0 or yy < 0 or xx >= R or yy >= R:
					continue
				var kk := yy * R + xx
				if filled[kk]:
					continue
				filled[kk] = 1
				for c in 3:
					data[kk * 3 + c] = data[k * 3 + c]
				nf.append(kk)
		front = nf
	return Image.create_from_data(R, R, false, Image.FORMAT_RGB8, data)


## The head's triangles `keep` as their own mesh, vertices pushed `off` along the normals (normals rebuilt when `rebuild`),
## skinning and UVs kept, the head's "under" squeezes carried over.
func _shell(m: Dictionary, keep: PackedInt32Array, off: PackedFloat32Array, rebuild: bool, under: Dictionary,
		wid: PackedInt32Array, mask: String) -> ArrayMesh:
	var pos: PackedVector3Array = m["pos"]
	var nrm: PackedVector3Array = m["nrm"]
	var uv: PackedVector2Array = m["uv"]
	var bones: PackedInt32Array = m["bones"]
	var weights: PackedFloat32Array = m["weights"]
	var per := bones.size() / pos.size()
	var remap := {}
	var src := PackedInt32Array()
	var ni := PackedInt32Array()
	for i in keep:
		if not remap.has(i):
			remap[i] = src.size()
			src.append(i)
		ni.append(remap[i])
	var np := PackedVector3Array()
	var nn := PackedVector3Array()
	var nu := PackedVector2Array()
	var nb := PackedInt32Array()
	var nw := PackedFloat32Array()
	for i in src:
		np.append(pos[i] + nrm[i] * off[i])
		nn.append(nrm[i])
		nu.append(uv[i])
		for j in per:
			nb.append(bones[i * per + j])
			nw.append(weights[i * per + j])
	if rebuild:
		var acc := {}
		for t in ni.size() / 3:
			var a := np[ni[t * 3]]
			var fn := (np[ni[t * 3 + 2]] - a).cross(np[ni[t * 3 + 1]] - a)
			for j in 3:
				var w := wid[src[ni[t * 3 + j]]]
				acc[w] = acc.get(w, Vector3.ZERO) + fn
		for j in src.size():
			var v: Vector3 = acc.get(wid[src[j]], Vector3.ZERO)
			if v.length_squared() > 1e-14:
				nn[j] = v.normalized() if v.dot(nrm[src[j]]) >= 0.0 else -v.normalized()
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = np
	a[Mesh.ARRAY_NORMAL] = nn
	a[Mesh.ARRAY_TEX_UV] = nu
	a[Mesh.ARRAY_BONES] = nb
	a[Mesh.ARRAY_WEIGHTS] = nw
	a[Mesh.ARRAY_INDEX] = ni
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {},
			Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0)
	var u := {}
	for key in under:
		var hp: PackedVector3Array = under[key]
		var sp := PackedVector3Array()
		for j in src.size():
			sp.append(hp[src[j]] + (np[j] - pos[src[j]]))
		u[key] = sp
	if not u.is_empty():
		mesh.set_meta("under", u)
	mesh.set_meta("mask", mask)
	return mesh


func _write_style(k: int, per_face: Dictionary) -> void:
	var s: Array = STYLES[k]
	var id: String = s[0]
	var first: ArrayMesh = per_face.get("head_h2", per_face.values()[0])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, first.surface_get_arrays(0), [], {},
			first.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
	for meta in first.get_meta_list():
		mesh.set_meta(meta, first.get_meta(meta))
	mesh.resource_name = id
	mesh.set_meta("per_face", per_face)
	mesh.set_meta("chan", s[3])
	mesh.set_meta("density", s[4])
	mesh.set_meta("hide_body", PackedInt32Array())
	ResourceSaver.save(mesh, OUT + id + ".res", ResourceSaver.FLAG_COMPRESS)
	var path := OUT + id + ".tres"
	var p: SoldierPart = load(path) if ResourceLoader.exists(path) else SoldierPart.new()
	if not ResourceLoader.exists(path):
		p.display_name = s[1]
		p.layer = SoldierPart.Layer.SKIN
		p.tags = PackedStringArray(["beard"])
		p.requires = {"face": "head"}
		p.tint = "none"
	p.id = StringName(id)
	p.slots = PackedStringArray(["lower_face"])
	p.mesh = ResourceLoader.load(OUT + id + ".res", "", ResourceLoader.CACHE_MODE_REPLACE)
	p.tri_count = mesh.surface_get_array_index_len(0) / 3
	ResourceSaver.save(p, path)
	print("saved %s: %d heads, %d tris on H2" % [id, per_face.size(), p.tri_count])


# --- bust ----------------------------------------------------------------------------------------------------------

## The bust placed like a fitted head (_fit_head's scale and crown alignment), without the neck cut or blend.
func _place_bust() -> void:
	var b_neck := _bind("Neck")
	var b_head := _bind("Head")
	var neck := _bone("Neck")
	var hw := PackedFloat32Array()
	hw.resize(bv.size())
	var top := -INF
	for i in bv.size():
		var w := 0.0
		for k in bper:
			if bb[i * bper + k] in [b_neck, b_head]:
				w += bw[i * bper + k]
		hw[i] = w
		if w > 0.5:
			top = maxf(top, bv[i].y)
	var body_skull := _skull(bv, func(i): return hw[i] > 0.9, top, 1.0)
	var mb := _aabb(sv)
	var m_top := mb.position.y + mb.size.y
	var s := body_skull.x / (0.5 * mb.size.x)
	var m_skull := Vector3.ZERO
	for it in 6:
		m_skull = _skull(sv, func(_i): return true, m_top, s)
		s = body_skull.x / m_skull.x
	for i in sv.size():
		var v := sv[i]
		sv[i] = Vector3(neck.x + (v.x - m_skull.y) * s, top + (v.y - m_top) * s, body_skull.z + (v.z - m_skull.z) * s)
	print("bust placed: scale %.5f, %s" % [s, _aabb(sv)])


## Debug: a channel over the texels it was rasterised to.
func _save_dbg(r: Dictionary, ch: PackedFloat32Array, name: String) -> void:
	var img := Image.create(R, R, false, Image.FORMAT_L8)
	var tex: PackedInt32Array = r["texel"]
	for i in tex.size():
		img.set_pixel(tex[i] % R, tex[i] / R, Color(ch[i], ch[i], ch[i]))
	img.save_png(dbg + name + ".png")
