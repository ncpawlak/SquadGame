extends "res://tools/fit_garment.gd"
## Fits a Meshy accessory (a rigid or snug piece, not cloth that drapes) onto the undressed base body, reusing the
## garment fitter's body, skin, texture and .tres code:
##   godot --headless --path . --script res://tools/fit_accessory.gd -- <accessory.fbx> <kind> <part id> [fingerless]
## kinds:
##   glove    a right-hand glove (fingers +Y, back of the hand +Z, thumb -X). Writes <id>_L (mirrored) and <id>_R in
##            slots glove_L / glove_R: placed rigidly on the hand frame (scaled to the hand's width below the knuckles,
##            fingertips at the body's), skinned from the nearest hand vertices (finger bones included), and the hand
##            under it hidden. `fingerless` tags it so (the fingertips stay visible).
##   wrist    a band round the Y axis (a wristband): <id>_L / <id>_R in wrist_L / wrist_R, just above the wrist joint,
##            each (height, angle) bin snugged onto the forearm (WRAP_EASE) keeping its thickness.
##   guard    a forearm guard (a plate with strap loops): the loops' tunnel axis is found (the projection with the largest
##            hole), the plate (the brighter texture) turned onto the back of the forearm with its narrow end at the
##            wrist, and snugged like a band. <id>_L / <id>_R in wrist_L / wrist_R on the ARMOUR layer.
##   headset  ear defenders with a headband over the crown (cups at ±X): rigid on the Head, scaled so the cushions
##            clear the ears, the band lifted onto the crown. Writes <id> (slot ears, needs no helmet) and <id>_cups (the
##            band cut off, for wearing under a helmet with a "mount" tag).
##   head     a bald Meshy head or bust (Y up, face +Z): scaled so its skull matches the body's, crowns aligned, cut under
##            the shirt collar with its neck faded onto the body's, skinned from the body's neck and head. Writes <id> in
##            slot face (SKIN layer, tag "head"), hiding the body's head and neck above the cut.
## The .res / textures / .tres are written like the garment fitter's (hide_body meta only); run --import and then
## fit_garment.gd -- --part <id> once the textures are new. New parts get the kind's layer, tags, requires and name;
## refitting keeps hand edits.

const GLOVE_TIP_GAP := 0.004
const GLOVE_INSIDE_TOL := 0.003
## How far the glove's palm and back stay off the skin (metres).
const GLOVE_CLEAR := 0.003
## Glove vertices deeper than this under the skin belong to the far side, not this one; one pass moves a vertex at most
## GLOVE_MAX_PUSH.
const GLOVE_MAX_DEPTH := 0.02
const GLOVE_MAX_PUSH := 0.006
## Thickening: slice length along the hand (m), the half-width across the palm's middle measured (m), and the slices over
## which the stretch fades out past the last slice with palm skin (the knuckles).
const GLOVE_SLICE := 0.01
const GLOVE_MID_A := 0.03
const GLOVE_FADE := 3.0
## Body hand band (metres along the hand from the wrist joint) whose width the glove's is scaled to: below the knuckles,
## above the thumb tip.
const GLOVE_BAND := Vector2(0.105, 0.125)
const WRAP_EASE := 0.003
const WRAP_H := 0.008
const WRAP_ANG := 32
## The band's middle this far up the forearm from the wrist joint; the guard's wrist end this far.
const WRIST_UP := 0.045
const GUARD_UP := 0.035
## The guard's length as a fraction of the forearm's (wrist to elbow).
const GUARD_LEN := 0.75
## Headset: room between the cushions and the ears, and between the band and the crown.
const CUP_CLEAR := 0.008
const BAND_CLEAR := 0.006
## A real cup's front-to-back depth (Peltor ComTac-class, m).
const CUP_DEPTH := 0.088

var o_v := PackedVector3Array()
var o_n := PackedVector3Array()
var o_uv := PackedVector2Array()
var o_idx := PackedInt32Array()
var o_mat: StandardMaterial3D


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		printerr("usage: -- <accessory.fbx> <glove|wrist|guard|headset|head> <part id> [fingerless]")
		quit(1)
		return
	o_mat = _load_garment(args[0].replace("\\", "/"))
	o_v = sv.duplicate()
	o_n = sn.duplicate()
	o_uv = suv.duplicate()
	o_idx = sidx.duplicate()
	_load_body()
	var kind: String = args[1]
	var id: String = args[2]
	var opts := PackedStringArray(args.slice(3))
	match kind:
		"glove":
			for side in [1, -1]:
				_reset(side > 0)
				var r := _fit_glove(side)
				_emit(id + _sfx(side), ["glove" + _sfx(side)], r, SoldierPart.Layer.OUTER,
					PackedStringArray(["fingerless"]) if opts.has("fingerless") else PackedStringArray(), {}, [])
		"wrist", "guard":
			for side in [1, -1]:
				_reset(side < 0 if kind == "guard" else false)
				var r := _fit_band(side) if kind == "wrist" else _fit_guard(side)
				_emit(id + _sfx(side), ["wrist" + _sfx(side)], r,
					SoldierPart.Layer.BASE if kind == "wrist" else SoldierPart.Layer.ARMOUR, PackedStringArray(), {}, [])
		"headset":
			_reset(false)
			var r := _fit_headset(false)
			_emit(id, ["ears"], r, SoldierPart.Layer.ACCESSORY, PackedStringArray(), {"headgear": ""}, [])
			_reset(false)
			r = _fit_headset(true)
			_emit(id + "_cups", ["ears"], r, SoldierPart.Layer.ACCESSORY, PackedStringArray(), {"headgear": "mount"}, [])
		"head":
			_reset(false)
			var r := _fit_head()
			_emit(id, ["face"], r, SoldierPart.Layer.SKIN, PackedStringArray(["head"]), {}, [])
		_:
			printerr("unknown kind ", kind)
			quit(1)
			return
	quit()


static func _sfx(side: int) -> String:
	return "_L" if side > 0 else "_R"


## Back to the source mesh, mirrored in X (winding flipped) when `mirror`.
func _reset(mirror: bool) -> void:
	sv = o_v.duplicate()
	sn = o_n.duplicate()
	suv = o_uv.duplicate()
	sidx = o_idx.duplicate()
	if mirror:
		for i in sv.size():
			sv[i].x = -sv[i].x
			sn[i].x = -sn[i].x
		for t in sidx.size() / 3:
			var k := sidx[t * 3 + 1]
			sidx[t * 3 + 1] = sidx[t * 3 + 2]
			sidx[t * 3 + 2] = k
	_weld()


func _bind(bone: String) -> int:
	var skin: Skin = body_mi.skin
	for i in skin.get_bind_count():
		var n := skin.get_bind_name(i)
		if n == "":
			n = sk.get_bone_name(skin.get_bind_bone(i))
		if n.ends_with("_" + bone) or n.ends_with(":" + bone):
			return i
	printerr("no bind for ", bone)
	return 0


## Saves the mesh (hide_body meta), its textures and the .tres; new parts get the given layer, tags and requires.
func _emit(id: String, part_slots: Array, r: Dictionary, layer: int, tags: PackedStringArray, req: Dictionary,
		hides: Array) -> void:
	slots = PackedStringArray(part_slots)
	out = SoldierPart.folder_for(slots[0])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = r["pos"]
	a[Mesh.ARRAY_NORMAL] = r["nrm"]
	a[Mesh.ARRAY_TEX_UV] = suv
	a[Mesh.ARRAY_BONES] = r["bones"]
	a[Mesh.ARRAY_WEIGHTS] = r["weights"]
	a[Mesh.ARRAY_INDEX] = sidx
	var st := SurfaceTool.new()
	st.create_from_arrays(a)
	st.generate_tangents()
	var mesh := st.commit()
	mesh.resource_name = id
	mesh.set_meta("hide_body", r["hide"])
	if r.has("under"):
		mesh.set_meta("under", r["under"])
	if r.has("skin_ratio"):
		mesh.set_meta("skin_ratio", r["skin_ratio"])
	ResourceSaver.save(mesh, out + id + ".res", ResourceSaver.FLAG_COMPRESS)
	print("saved %s.res: %d verts, %d tris, hides %d body tris, %s" % [id, sv.size(), sidx.size() / 3,
		(r["hide"] as PackedInt32Array).size(), mesh.get_aabb()])
	_textures(id, o_mat)
	var path := out + id + ".tres"
	var fresh := not ResourceLoader.exists(path)
	_write_part(id)
	if fresh:
		var p: SoldierPart = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
		p.layer = layer as SoldierPart.Layer
		p.tags = tags
		p.requires = req
		p.hides_slots = PackedStringArray(hides)
		ResourceSaver.save(p, path)


## Every vertex on one bone.
func _rigid(n: int, bone: String) -> Array:
	var b := _bind(bone)
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	for i in n:
		bones.append_array([b, 0, 0, 0])
		weights.append_array([1.0, 0.0, 0.0, 0.0])
	return [bones, weights]


## Skin weights from the 4 nearest body vertices `take` accepts (inverse distance), the strongest 4 bones kept.
func _copy_weights(pos: PackedVector3Array, take: Callable) -> Array:
	var g := _build_grid(bv, take)
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	for q in pos:
		var nb := _nearest(g, bv, q, 4)
		if nb.is_empty():
			nb = _nearest(g, bv, q, 4, 5)
		var d := {}
		for e in nb:
			var f := 1.0 / maxf(e[1], 0.002)
			for k in bper:
				var w := bw[e[0] * bper + k]
				if w > 0.0:
					d[bb[e[0] * bper + k]] = d.get(bb[e[0] * bper + k], 0.0) + w * f
		var pairs := []
		for bone in d:
			pairs.append([bone, d[bone]])
		pairs.sort_custom(func(x, y): return x[1] > y[1])
		var tot := 0.0
		for k in mini(4, pairs.size()):
			tot += pairs[k][1]
		for k in 4:
			bones.append(pairs[k][0] if k < pairs.size() else 0)
			weights.append(pairs[k][1] / tot if k < pairs.size() else 0.0)
	return [bones, weights]


## Body triangles whose three vertices are all covered.
func _tris(covered: PackedByteArray) -> PackedInt32Array:
	var idx: PackedInt32Array = body_mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	var hide := PackedInt32Array()
	for t in idx.size() / 3:
		if covered[idx[t * 3]] and covered[idx[t * 3 + 1]] and covered[idx[t * 3 + 2]]:
			hide.append(t)
	return hide


# --- glove --------------------------------------------------------------------------------------------------------

func _fit_glove(side: int) -> Dictionary:
	var lr := "Left" if side > 0 else "Right"
	var h := _bone(lr + "Hand")
	var f := (_bone(lr + "HandMiddle4") - h).normalized()
	var a := _bone(lr + "HandIndex1") - _bone(lr + "HandPinky1")
	a = (a - f * a.dot(f)).normalized()
	var n := f.cross(a)
	if n.y < 0.0:
		n = -n
	var hand := PackedInt32Array()
	var tip := 0.0
	for i in bv.size():
		if bv[i].x * side > 0.0 and barm[i] * side > 0.5 and (bv[i] - h).dot(f) > -0.01:
			hand.append(i)
			tip = maxf(tip, (bv[i] - h).dot(f))
	# The body's width (across the hand) and middle in the band below the knuckles.
	var ba := Vector2(INF, -INF)
	var bn_ := Vector2(INF, -INF)
	for i in hand:
		var q := bv[i] - h
		if q.dot(f) >= GLOVE_BAND.x and q.dot(f) <= GLOVE_BAND.y:
			ba = Vector2(minf(ba.x, q.dot(a)), maxf(ba.y, q.dot(a)))
			bn_ = Vector2(minf(bn_.x, q.dot(n)), maxf(bn_.y, q.dot(n)))
	var top := -INF
	for v in sv:
		top = maxf(top, v.y)
	# Scale so the glove's band (the same distance below its fingertips) is the hand's width plus room for the cloth.
	var s := 0.14
	var gx := Vector2.ZERO
	var gz := Vector2.ZERO
	for it in 4:
		gx = Vector2(INF, -INF)
		gz = Vector2(INF, -INF)
		for v in sv:
			var below := (top - v.y) * s
			if below >= tip + GLOVE_TIP_GAP - GLOVE_BAND.y and below <= tip + GLOVE_TIP_GAP - GLOVE_BAND.x:
				gx = Vector2(minf(gx.x, v.x), maxf(gx.y, v.x))
				gz = Vector2(minf(gz.x, v.z), maxf(gz.y, v.z))
		s = (ba.y - ba.x + 0.006) / (gx.y - gx.x)
	# Glove X (thumb -X on the right glove, +X on the mirrored left) -> the hand's thumb side; Y -> fingers; Z -> back.
	var basis := Basis(a * side, f, n)
	var lc := Vector3((gx.x + gx.y) * 0.5, top, (gz.x + gz.y) * 0.5)
	var anchor := h + f * (tip + GLOVE_TIP_GAP) + a * (ba.x + ba.y) * 0.5 + n * (bn_.x + bn_.y) * 0.5
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	for i in sv.size():
		pos.append(anchor + basis * ((sv[i] - lc) * s))
		nrm.append((basis * sn[i]).normalized())
	print("%s glove: scale %.4f, hand %.3f wide (band), tip %.3f; glove %.3f long" % [lr, s, ba.y - ba.x, tip,
		_aabb(sv).size.y * s])
	var cuff := INF
	for p in pos:
		cuff = minf(cuff, (p - h).dot(f))
	# Meshy's hand is thinner than the body's and its thumb lies differently, so the skin would poke through: push the
	# glove out of the palm and back (not the fingers, whose pose differs) and hide what it covers. A full glove hides
	# the whole hand past its cuff (fingers and thumb included).
	var palm := func(i): return bv[i].x * side > 0.0 and barm[i] * side > 0.5 and bfinger[i] < 0.5 \
		and (bv[i] - h).dot(f) > cuff + 0.01
	var fingerless := OS.get_cmdline_user_args().has("fingerless")
	var whole := func(i): return bv[i].x * side > 0.0 and barm[i] * side > 0.5
	if fingerless:
		pos = _glove_thicken(pos, palm, h, f, a, n, (ba.x + ba.y) * 0.5)
		pos = _glove_push(pos, palm, whole)
	else:
		# The hand under a full glove is hidden; only the wrist skin left showing at the cuff can poke through.
		pos = _glove_push(pos, func(i): return whole.call(i) and (bv[i] - h).dot(f) < cuff + 0.015, whole)
	var g := _build_grid(pos, func(_i): return true)
	var covered := PackedByteArray()
	covered.resize(bv.size())
	for i in bv.size():
		if bv[i].x * side <= 0.0 or barm[i] * side < 0.5 or (bv[i] - h).dot(f) < cuff + 0.01:
			continue
		if not fingerless:
			covered[i] = 1
			continue
		if bfinger[i] >= 0.5:
			continue
		var nb := _nearest(g, pos, bv[i], 1, 1)
		if not nb.is_empty() and (bv[i] - pos[nb[0][0]]).dot(nrm[nb[0][0]]) < GLOVE_INSIDE_TOL:
			covered[i] = 1
	var w := _copy_weights(pos, func(i): return bv[i].x * side > 0.0 and barm[i] * side > 0.5)
	return {"pos": pos, "nrm": nrm, "bones": w[0], "weights": w[1], "hide": _tris(covered)}


## Meshy's glove is far thinner (palm to back) than the body's hand, so pushing it out vertex by vertex tears it. Per
## GLOVE_SLICE slice along the hand, stretch the glove (palm-to-back axis `n`) so the middle of its cross-section spans
## the palm's middle plus clearance, eased between slices and off past the knuckles; the push then mops up the rest.
func _glove_thicken(pos: PackedVector3Array, take: Callable, h: Vector3, f: Vector3, a: Vector3, n: Vector3,
		mid_a: float) -> PackedVector3Array:
	var lo := INF
	var hi := -INF
	for p in pos:
		lo = minf(lo, (p - h).dot(f))
		hi = maxf(hi, (p - h).dot(f))
	var nb_ := int(ceil((hi - lo) / GLOVE_SLICE)) + 1
	var body := []
	var glove := []
	for k in nb_:
		body.append(Vector2(INF, -INF))
		glove.append(Vector2(INF, -INF))
	for i in bv.size():
		if not take.call(i):
			continue
		var q := bv[i] - h
		if absf(q.dot(a) - mid_a) > GLOVE_MID_A:
			continue
		var k := int((q.dot(f) - lo) / GLOVE_SLICE)
		if k >= 0 and k < nb_:
			body[k] = Vector2(minf(body[k].x, q.dot(n)), maxf(body[k].y, q.dot(n)))
	for p in pos:
		var q := p - h
		if absf(q.dot(a) - mid_a) > GLOVE_MID_A:
			continue
		var k := int((q.dot(f) - lo) / GLOVE_SLICE)
		glove[k] = Vector2(minf(glove[k].x, q.dot(n)), maxf(glove[k].y, q.dot(n)))
	# Per slice: [stretch, glove centre, body centre]; slices without palm skin keep the glove as is.
	var sc := PackedFloat32Array()
	var gc := PackedFloat32Array()
	var bc := PackedFloat32Array()
	var have := PackedByteArray()
	for k in nb_:
		var ok: bool = body[k].x < INF and glove[k].x < INF and glove[k].y - glove[k].x > 0.004
		have.append(1 if ok else 0)
		if ok:
			var want: float = body[k].y - body[k].x + 2.0 * (GLOVE_CLEAR + 0.0015)
			sc.append(maxf(1.0, want / (glove[k].y - glove[k].x)))
			gc.append((glove[k].x + glove[k].y) * 0.5)
			bc.append((body[k].x + body[k].y) * 0.5)
		else:
			sc.append(1.0)
			gc.append(0.0)
			bc.append(0.0)
	# Fill gaps from the nearest slice with skin, fading the stretch over GLOVE_FADE slices.
	var fs := sc.duplicate()
	var fg := gc.duplicate()
	var fb := bc.duplicate()
	for k in nb_:
		if have[k]:
			continue
		var best := -1
		for j in nb_:
			if have[j] and (best < 0 or absi(j - k) < absi(best - k)):
				best = j
		if best < 0:
			continue
		var t := clampf(1.0 - float(absi(best - k)) / GLOVE_FADE, 0.0, 1.0)
		fs[k] = lerpf(1.0, sc[best], t)
		fg[k] = gc[best]
		fb[k] = lerpf(gc[best], bc[best], t)
	for k in nb_:
		if have[k]:
			print("glove slice %d: body %.3f thick, glove %.3f, stretch %.2f, shift %.3f" % [k,
				body[k].y - body[k].x, glove[k].y - glove[k].x, sc[k], bc[k] - gc[k]])
	# Smooth along the hand so slice edges don't step.
	for it in 3:
		var s2 := fs.duplicate()
		var b2 := fb.duplicate()
		var g2 := fg.duplicate()
		for k in range(1, nb_ - 1):
			s2[k] = (fs[k - 1] + 2.0 * fs[k] + fs[k + 1]) * 0.25
			b2[k] = (fb[k - 1] + 2.0 * fb[k] + fb[k + 1]) * 0.25
			g2[k] = (fg[k - 1] + 2.0 * fg[k] + fg[k + 1]) * 0.25
		fs = s2
		fb = b2
		fg = g2
	var out_ := PackedVector3Array()
	out_.resize(pos.size())
	for i in pos.size():
		var q := pos[i] - h
		var x := clampf((q.dot(f) - lo) / GLOVE_SLICE - 0.5, 0.0, nb_ - 1.0)
		var k0 := int(x)
		var k1 := mini(k0 + 1, nb_ - 1)
		var w := x - k0
		var s := lerpf(fs[k0], fs[k1], w)
		var g := lerpf(fg[k0], fg[k1], w)
		var b := lerpf(fb[k0], fb[k1], w)
		var u := q.dot(n)
		out_[i] = pos[i] + n * (b + (u - g) * s - u)
	return out_


## Moves glove vertices that lie inside (or within GLOVE_CLEAR of) the body skin `take` accepts out along its
## normals, the push spread over neighbours so the leather bulges smoothly instead of denting. The nearest skin is looked
## up among everything `near` accepts (the whole hand), so a glove finger finds its finger, not the knuckles beside it,
## and is left alone.
func _glove_push(pos: PackedVector3Array, take: Callable, near: Callable) -> PackedVector3Array:
	var grid := _build_grid(bv, near)
	var adj := _adjacency()
	for it in 10:
		var push := PackedVector3Array()
		push.resize(pos.size())
		var moved := 0
		for i in pos.size():
			# Signed distance to the skin along the (distance-weighted) normal of the nearest few skin vertices. Taking
			# the worst of several neighbours instead reads the far side of the thin hand (palm normal under the back)
			# and throws vertices through it, shredding the glove.
			var nb := _nearest(grid, bv, pos[i], 3, 1)
			if nb.is_empty() or not take.call(nb[0][0]):
				continue
			var nrm_ := Vector3.ZERO
			for e in nb:
				nrm_ += bn[e[0]] / maxf(e[1], 0.001)
			nrm_ = nrm_.normalized()
			var d := (pos[i] - bv[nb[0][0]]).dot(nrm_)
			if d < GLOVE_CLEAR and d > -GLOVE_MAX_DEPTH:
				push[i] = nrm_ * minf(GLOVE_CLEAR - d, GLOVE_MAX_PUSH)
				moved += 1
		for s in 3:
			var nxt := push.duplicate()
			for i in pos.size():
				var acc := Vector3.ZERO
				for j in adj[i]:
					acc += push[j]
				var avg := acc / maxf(adj[i].size(), 1)
				nxt[i] = avg if avg.length() > push[i].length() else push[i]
			push = nxt
		for i in pos.size():
			pos[i] += push[i]
		for i in pos.size():
			pos[i] = pos[weld[i]]
		print("glove push-out pass %d: %d vertices inside" % [it, moved])
		if moved == 0:
			break
	return pos


# --- bands round the forearm --------------------------------------------------------------------------------------

## The forearm's frame on one side: wrist joint, axis toward the hand, back of the forearm (up in the T pose).
func _forearm(side: int) -> Dictionary:
	var lr := "Left" if side > 0 else "Right"
	var w := _bone(lr + "Hand")
	var d := (w - _bone(lr + "ForeArm")).normalized()
	var up := (Vector3.UP - d * d.y).normalized()
	return {"w": w, "d": d, "up": up, "side": up.cross(d)}


## Body forearm skin per (height bin along d from `c`, angle bin) about the axis through `c`: the outermost radius.
func _arm_profile(side: int, c: Vector3, fr: Dictionary, h0: float, h1: float) -> Dictionary:
	var d: Vector3 = fr["d"]
	var prof := {}
	for i in bv.size():
		if bv[i].x * side <= 0.0 or barm[i] * side < 0.3 or bfinger[i] > 0.05:
			continue
		var q := bv[i] - c
		var hh := q.dot(d)
		if hh < h0 - 0.02 or hh > h1 + 0.02:
			continue
		var r := Vector2(q.dot(fr["side"]), q.dot(fr["up"]))
		if r.length() > 0.08:
			continue
		var k := Vector2i(floori(hh / WRAP_H), _ang(r))
		prof[k] = maxf(prof.get(k, 0.0), r.length())
	return prof


static func _ang(r: Vector2) -> int:
	return posmod(int(floor((r.angle() + PI) / TAU * WRAP_ANG)), WRAP_ANG)


static func _lookup(prof: Dictionary, hb: int, a: int) -> float:
	for reach in 4:
		var best := -1.0
		for dh in range(-reach, reach + 1):
			for da in range(-reach, reach + 1):
				best = maxf(best, prof.get(Vector2i(hb + dh, posmod(a + da, WRAP_ANG)), -1.0))
		if best > 0.0:
			return best
	return -1.0


## Places the piece (already in arm space round `c` along fr.d) snug on the forearm: each vertex moves radially so its
## (height, angle) bin's innermost point sits WRAP_EASE off the skin, keeping the piece's thickness. Returns the hide
## set too (skin under the piece's footprint, a bin in from its ends).
func _snug(pos: PackedVector3Array, side: int, c: Vector3, fr: Dictionary) -> Dictionary:
	var d: Vector3 = fr["d"]
	var h0 := INF
	var h1 := -INF
	for p in pos:
		h0 = minf(h0, (p - c).dot(d))
		h1 = maxf(h1, (p - c).dot(d))
	var arm := _arm_profile(side, c, fr, h0, h1)
	var inner := {}
	var polar := []
	for p in pos:
		var q := p - c
		var r := Vector2(q.dot(fr["side"]), q.dot(fr["up"]))
		var k := Vector2i(floori(q.dot(d) / WRAP_H), _ang(r))
		polar.append([k, r])
		inner[k] = minf(inner.get(k, INF), r.length())
	var moved := PackedVector3Array()
	for i in pos.size():
		var k: Vector2i = polar[i][0]
		var r: Vector2 = polar[i][1]
		var skin := _lookup(arm, k.x, k.y)
		var rin: float = inner[k]
		if skin < 0.0 or r.length() < 1e-5:
			moved.append(pos[i])
			continue
		var nr := r.length() - rin + skin + WRAP_EASE
		var r2 := r.normalized() * nr
		moved.append(c + d * (pos[i] - c).dot(d) + fr["side"] * r2.x + fr["up"] * r2.y)
	var covered := PackedByteArray()
	covered.resize(bv.size())
	for i in bv.size():
		if bv[i].x * side <= 0.0 or barm[i] * side < 0.3:
			continue
		var q := bv[i] - c
		var hh := q.dot(d)
		if hh < h0 + WRAP_H or hh > h1 - WRAP_H:
			continue
		var r := Vector2(q.dot(fr["side"]), q.dot(fr["up"]))
		if r.length() < 0.08 and inner.has(Vector2i(floori(hh / WRAP_H), _ang(r))):
			covered[i] = 1
	return {"pos": moved, "hide": _tris(covered)}


## Local frame (axis = local Y) -> the forearm, scaled so its hole fits the arm, its middle `up_by` above the wrist.
func _wrap(side: int, axis_y: Basis, centre: Vector3, hole: float, up_by: float, align_end := 0.0,
		length := 0.0) -> Dictionary:
	var fr := _forearm(side)
	var d: Vector3 = fr["d"]
	# local Y -> -d (up the arm), local back (+Z of axis_y frame) -> the back of the forearm.
	var to_arm := Basis(fr["side"], -d, fr["up"]) * axis_y.inverse()
	var c: Vector3 = fr["w"] - d * up_by
	var prof := _arm_profile(side, c, fr, -0.02, 0.02)
	var arm_r := 0.0
	var cnt := 0
	for k in prof:
		arm_r += prof[k]
		cnt += 1
	arm_r /= maxi(cnt, 1)
	var s := (arm_r + WRAP_EASE) / hole
	if length > 0.0:
		# Sized by its length along the arm (a fraction of the forearm) instead of its hole.
		s = GUARD_LEN * (fr["w"] as Vector3).distance_to(_bone(("Left" if side > 0 else "Right") + "ForeArm")) / length
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	for i in sv.size():
		pos.append(c + to_arm * ((sv[i] - centre) * s))
		nrm.append((to_arm * sn[i]).normalized())
	if align_end != 0.0:
		# Slide so the wrist end (the lowest along d... i.e. furthest toward the hand) sits align_end above the joint.
		var far := -INF
		for p in pos:
			far = maxf(far, (p - fr["w"]).dot(d))
		for i in pos.size():
			pos[i] -= d * (far + align_end)
	print("%s band: arm radius %.4f, hole %.4f -> scale %.4f, %.3f long" % [_sfx(side), arm_r, hole, s,
		_aabb(sv).size.y * s])
	var sn_ := _snug(pos, side, c, fr)
	return {"pos": sn_["pos"], "nrm": nrm, "hide": sn_["hide"], "fr": fr}


## The hole of a piece seen along local Y: the inner radius round its centre (min radius in the middle third).
func _hole(axis_y: Basis) -> Array:
	var inv := axis_y.inverse()
	var lp := PackedVector3Array()
	for v in sv:
		lp.append(inv * v)
	var b := _aabb(lp)
	var c := b.get_center()
	# Largest empty circle on a grid over the projection (subsampled points).
	var pts := PackedVector2Array()
	var step := maxi(1, lp.size() / 2500)
	for i in range(0, lp.size(), step):
		pts.append(Vector2(lp[i].x, lp[i].z))
	var best := -1.0
	var bc := Vector2(c.x, c.z)
	for gx in 25:
		for gz in 25:
			var q := Vector2(b.position.x + b.size.x * (gx + 0.5) / 25.0, b.position.z + b.size.z * (gz + 0.5) / 25.0)
			var m := INF
			for p in pts:
				m = minf(m, q.distance_squared_to(p))
				if m < best:
					break
			if m > best:
				best = m
				bc = q
	var centre := axis_y * Vector3(bc.x, c.y, bc.y)
	return [centre, sqrt(best)]


func _fit_band(side: int) -> Dictionary:
	var hl := _hole(Basis())
	var r := _wrap(side, Basis(), hl[0], hl[1], WRIST_UP)
	r.merge({"bones": PackedInt32Array(), "weights": PackedFloat32Array()})
	var w := _copy_weights(r["pos"], func(i): return bv[i].x * side > 0.0 and barm[i] * side > 0.5 and bfinger[i] < 0.05)
	r["bones"] = w[0]
	r["weights"] = w[1]
	return r


## Tunnel axis: the plate's long axis (the principal axis of its bright vertices); the straps loop round it.
func _tunnel(lum: PackedFloat32Array, mean: float) -> Basis:
	var pc := Vector3.ZERO
	var pts := PackedVector3Array()
	for i in sv.size():
		if lum[i] > mean:
			pts.append(sv[i])
			pc += sv[i]
	pc /= pts.size()
	var cov := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	for v in pts:
		var q := v - pc
		cov[0] += q * q.x
		cov[1] += q * q.y
		cov[2] += q * q.z
	var m := Basis(cov[0], cov[1], cov[2])
	var d := Vector3(1, 1, 1).normalized()
	for it in 64:
		d = (m * d).normalized()
	if d.y < 0.0:
		d = -d
	print("guard tunnel axis %s" % d)
	return _frame(d)


func _lum() -> PackedFloat32Array:
	var img := o_mat.albedo_texture.get_image()
	if img.is_compressed():
		img.decompress()
	var lum := PackedFloat32Array()
	for i in sv.size():
		var uv := suv[i]
		var px := img.get_pixel(clampi(int(uv.x * img.get_width()), 0, img.get_width() - 1),
			clampi(int(uv.y * img.get_height()), 0, img.get_height() - 1))
		lum.append(px.get_luminance())
	return lum

static func _frame(y: Vector3) -> Basis:
	var x := Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.FORWARD
	x = (x - y * x.dot(y)).normalized()
	return Basis(x, y, x.cross(y))


func _fit_guard(side: int) -> Dictionary:
	# The plate: brighter texels; its direction off the axis is the frame's back (+Z), its narrow end the wrist (-Y).
	var lum := _lum()
	var mean := 0.0
	for l in lum:
		mean += l
	mean /= lum.size()
	var ax := _tunnel(lum, mean)
	var hl := _hole(ax)
	var centre: Vector3 = hl[0]
	var y := ax.y
	var pc := Vector3.ZERO
	var pn := 0
	for i in sv.size():
		if lum[i] > mean:
			pc += sv[i]
			pn += 1
	pc = pc / pn - centre
	var back := (pc - y * pc.dot(y)).normalized()
	var across := y.cross(back)
	# Width of the plate at each end of the axis.
	var lo := INF
	var hi := -INF
	for v in sv:
		lo = minf(lo, (v - centre).dot(y))
		hi = maxf(hi, (v - centre).dot(y))
	var wl := Vector2(INF, -INF)
	var wh := Vector2(INF, -INF)
	for i in sv.size():
		if lum[i] <= mean:
			continue
		var t := (sv[i] - centre).dot(y)
		var x := (sv[i] - centre).dot(across)
		if t < lo + (hi - lo) * 0.2:
			wl = Vector2(minf(wl.x, x), maxf(wl.y, x))
		elif t > hi - (hi - lo) * 0.2:
			wh = Vector2(minf(wh.x, x), maxf(wh.y, x))
	if wl.y - wl.x > wh.y - wh.x:
		y = -y    # the narrow end goes toward the hand (-Y of the frame)
		across = -across
	print("guard plate widths: %.3f / %.3f" % [wl.y - wl.x, wh.y - wh.x])
	var frame := Basis(across, y, back)
	var r := _wrap(side, frame, centre, hl[1], GUARD_UP + 0.12, GUARD_UP, (hi - lo))
	var w := _copy_weights(r["pos"], func(i): return bv[i].x * side > 0.0 and barm[i] * side > 0.5 and bfinger[i] < 0.05)
	r["bones"] = w[0]
	r["weights"] = w[1]
	return r


# --- headset ------------------------------------------------------------------------------------------------------

func _fit_headset(cups_only: bool) -> Dictionary:
	# Meshy poses the headset collapsed (cushions nearly touching) with cups as deep as a real one, so one scale can't
	# fit it: the cups are scaled to a real cup's depth and slid out onto the ears, the band between them is
	# stretched across the head and laid over the crown.
	var b := _aabb(sv)
	var c := b.get_center()
	# The band's underside (the thin bridge over the middle) and the cushions' inner face below it.
	var band_low := INF
	for v in sv:
		if absf(v.x - c.x) < b.size.x * 0.05:
			band_low = minf(band_low, v.y)
	# The cushions' faces: inward-facing vertices below the band (10th percentile of their reach from the middle).
	var low_cut := band_low - b.size.y * 0.1
	var xs := PackedFloat32Array()
	for i in sv.size():
		var dx := sv[i].x - c.x
		if sv[i].y < low_cut and sn[i].x * signf(dx) < -0.7 and absf(dx) > b.size.x * 0.05:
			xs.append(absf(dx))
	xs.sort()
	var inner := xs[xs.size() / 10]
	var cb := AABB()
	var first := true
	var cup := AABB()
	var cfirst := true
	for i in sv.size():
		var v := sv[i]
		var dx := v.x - c.x
		if absf(dx) >= inner and v.y < low_cut:
			if cfirst:
				cup = AABB(v, Vector3.ZERO)
				cfirst = false
			else:
				cup = cup.expand(v)
			if absf(dx) < inner + b.size.x * 0.04 and sn[i].x * signf(dx) < -0.7:
				if first:
					cb = AABB(v, Vector3.ZERO)
					first = false
				else:
					cb = cb.expand(v)
	var cush := Vector3(0.0, cb.get_center().y, cup.get_center().z)
	var s := CUP_DEPTH / cup.size.z
	var cup_top := cup.position.y + cup.size.y
	# The head at the ears: widest point of the head; the ear's middle is the side-most band within 1 cm of it.
	var neck := _bone("Neck")
	var head_top := -INF
	var half := 0.0
	for i in bv.size():
		if bv[i].y > neck.y + 0.04 and absf(barm[i]) < 0.1:
			head_top = maxf(head_top, bv[i].y)
			half = maxf(half, absf(bv[i].x - neck.x))
	# The ears: what sticks out past the skull (its width over the top half of the head).
	var skull := 0.0
	for i in bv.size():
		if bv[i].y > head_top - 0.09 and absf(barm[i]) < 0.1:
			skull = maxf(skull, absf(bv[i].x - neck.x))
	var em := Vector3.ZERO
	var en := 0
	for i in bv.size():
		if bv[i].y > neck.y + 0.04 and absf(barm[i]) < 0.1 and absf(bv[i].x - neck.x) > skull + 0.003:
			em += bv[i]
			en += 1
	em /= maxi(en, 1)
	var reach := half + CUP_CLEAR
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	for i in sv.size():
		var v := sv[i]
		var dx := v.x - c.x
		var ax := absf(dx)
		var x := reach * dx / inner if ax < inner else signf(dx) * (reach + (ax - inner) * s)
		pos.append(Vector3(neck.x + x, em.y + (v.y - cush.y) * s, em.z + (v.z - cush.z) * s))
		nrm.append(sn[i])
	# The crown's profile across the ear plane: the head's top at each x (2 mm bins).
	var prof := {}
	for i in bv.size():
		if bv[i].y > em.y and absf(barm[i]) < 0.1 and absf(bv[i].z - em.z) < 0.03:
			var k := int(roundf((bv[i].x - neck.x) / 0.002))
			prof[k] = maxf(prof.get(k, -INF), bv[i].y)
	var top_y := em.y + (cup_top - cush.y) * s
	var low_s := em.y + (band_low - cush.y) * s
	var lift_max := 0.0
	for i in pos.size():
		if pos[i].y <= top_y:
			continue
		# Lift by what this x needs to clear the crown, faded in above the cups' tops.
		var xx := clampf(pos[i].x - neck.x, -reach, reach)
		var k := int(roundf(xx / 0.002))
		var h := -INF
		for d in range(-3, 4):
			h = maxf(h, prof.get(k + d, -INF))
		if h == -INF:
			continue
		var lift := maxf(0.0, h + BAND_CLEAR - low_s)
		var f := clampf((pos[i].y - top_y) / maxf(low_s - top_y, 1e-4), 0.0, 1.0)
		pos[i].y += lift * f
		lift_max = maxf(lift_max, lift * f)
	var cup_r := 0.5 * cup.size.z
	print("headset: scale %.4f, head %.3f wide at the ears (y %.3f z %.3f, %d verts), skull %.3f, cushion face %.3f at (%.3f, %.3f); band lifted up to %.3f" % [
		s, half * 2.0, em.y, em.z, en, skull * 2.0, inner, cush.y, cush.z, lift_max])
	if cups_only:
		# Drop every triangle with a vertex above the cups' tops (the band and its sliders).
		var keep := PackedInt32Array()
		for tr in sidx.size() / 3:
			var ok := true
			for j in 3:
				if pos[sidx[tr * 3 + j]].y > top_y + 0.004:
					ok = false
			if ok:
				keep.append_array([sidx[tr * 3], sidx[tr * 3 + 1], sidx[tr * 3 + 2]])
		var used := {}
		var remap := PackedInt32Array()
		remap.resize(sv.size())
		var npos := PackedVector3Array()
		var nn := PackedVector3Array()
		var nuv := PackedVector2Array()
		for k in keep:
			if not used.has(k):
				used[k] = npos.size()
				npos.append(pos[k])
				nn.append(nrm[k])
				nuv.append(suv[k])
		for j in keep.size():
			keep[j] = used[keep[j]]
		print("headset cups: %d -> %d tris" % [sidx.size() / 3, keep.size() / 3])
		pos = npos
		nrm = nn
		suv = nuv
		sidx = keep
		sv = npos
	# Hide the ears under the cushions.
	var covered := PackedByteArray()
	covered.resize(bv.size())
	for i in bv.size():
		if bv[i].y > neck.y + 0.04 and absf(barm[i]) < 0.1 and absf(bv[i].x - neck.x) > half - 0.02 \
				and Vector2(bv[i].y - em.y, bv[i].z - em.z).length() < cup_r * s * 0.6:
			covered[i] = 1
	var w := _rigid(pos.size(), "Head")
	return {"pos": pos, "nrm": nrm, "bones": w[0], "weights": w[1], "hide": _tris(covered)}


# --- head ---------------------------------------------------------------------------------------------------------

## The skull band (metres below the crown) whose width and depth the head is scaled and centred by: above the ears and
## brow, where every head is just skull.
const SKULL_BAND := Vector2(0.03, 0.07)
## The neck cut, this far below the shirt collar's lowest lip; the head's neck is blended onto the body's from the cut
## (exactly the body's) up to NECK_BLEND above it (the head's own).
const NECK_UNDER_COLLAR := 0.015
const NECK_BLEND := 0.06
const NECK_INSET := 0.006
const NECK_REACH := 0.09
const NECK_BINS := 24
## Head skin this far proud of its own neck surface (the chin, the jaw) starts to be spared the neck blend; fully at twice.
const CHIN_PROUD := 0.012


## A Meshy head or bust (Y up, face +Z): scaled uniformly so its skull matches the body's over SKULL_BAND, crowns
## aligned; cut under the collar, its neck faded onto the body's so the seam closes; skinned from the body's neck and head;
## the body above the cut hidden.
func _fit_head() -> Dictionary:
	var neck := _bone("Neck")
	var b_neck := _bind("Neck")
	var b_head := _bind("Head")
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
	# The Meshy head's crown and skull, iterated since its band depends on the scale.
	var mb := _aabb(sv)
	var m_top := mb.position.y + mb.size.y
	var s := body_skull.x / (0.5 * mb.size.x)
	var m_skull := Vector3.ZERO
	for it in 6:
		m_skull = _skull(sv, func(_i): return true, m_top, s)
		s = body_skull.x / m_skull.x
	print("head: body crown %.3f, skull half-width %.4f (z %.4f); source %s, skull half-width %.3f; scale %.5f" % [
		top, body_skull.x, body_skull.z, mb, m_skull.x, s])
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	for i in sv.size():
		var v := sv[i]
		pos.append(Vector3(neck.x + (v.x - m_skull.y) * s, top + (v.y - m_top) * s, body_skull.z + (v.z - m_skull.z) * s))
		nrm.append(sn[i])
	sv = pos
	# The collar: the combat shirt's top near the neck, lowest round it.
	var cut := neck.y + 0.03
	var shirt := PartCatalog.get_part(&"shirt_combat")
	var tops := PackedFloat32Array()
	tops.resize(NECK_BINS)
	tops.fill(-INF)
	if shirt != null:
		var sp: PackedVector3Array = shirt.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for v in sp:
			var d := Vector2(v.x - neck.x, v.z - neck.z)
			if v.y > neck.y - 0.06 and d.length() < 0.09:
				var k := int(floor((atan2(d.y, d.x) + PI) / TAU * NECK_BINS)) % NECK_BINS
				tops[k] = maxf(tops[k], v.y)
		var lip := INF
		for t in tops:
			if t > -INF:
				lip = minf(lip, t)
		print("head: collar lip lowest %.3f, highest %.3f (neck bone %.3f)" % [lip, Array(tops).max(), neck.y])
		cut = lip - NECK_UNDER_COLLAR
	# Cut: triangles wholly below go, the rest have their low corners raised onto the cut.
	var keep := PackedInt32Array()
	for t in sidx.size() / 3:
		var any := false
		for j in 3:
			if sv[sidx[t * 3 + j]].y >= cut:
				any = true
		if any:
			keep.append_array([sidx[t * 3], sidx[t * 3 + 1], sidx[t * 3 + 2]])
	sn = nrm
	_compact(keep)
	for i in sv.size():
		sv[i].y = maxf(sv[i].y, cut)
	# The body's neck: centre (its skin's box middle, within NECK_REACH of the bone) and radius per (1 cm, angle) bin,
	# the innermost skin there, since the trapezius and jaw share the bins farther out.
	var prof := {}
	var cen := {}
	var near := func(i: int) -> bool:
		return hw[i] > 0.3 and bv[i].y > cut - 0.02 and bv[i].y < cut + NECK_BLEND + 0.02 \
				and Vector2(bv[i].x - neck.x, bv[i].z - neck.z).length() < NECK_REACH
	for i in bv.size():
		if near.call(i):
			var yk := int(floor(bv[i].y / 0.01))
			var b: Rect2 = cen.get(yk, Rect2(bv[i].x, bv[i].z, 0, 0))
			cen[yk] = b.expand(Vector2(bv[i].x, bv[i].z))
	for yk in cen:
		cen[yk] = (cen[yk] as Rect2).get_center()
	for i in bv.size():
		if near.call(i):
			var yk := int(floor(bv[i].y / 0.01))
			var d := Vector2(bv[i].x, bv[i].z) - (cen[yk] as Vector2)
			var key := Vector2i(yk, _neck_bin(d))
			if d.length() > 0.02:
				prof[key] = minf(prof.get(key, INF), d.length())
	# The head's own neck: its innermost skin per (1 cm, angle) bin round the body's centre. What stands proud of it
	# (a long face's chin and jaw) is the face, not neck, and is left alone.
	var centre := func(yk: int):
		for up in 8:
			if cen.has(yk + up):
				return cen[yk + up]
		return null
	var hprof := {}
	for i in sv.size():
		if sv[i].y > cut + NECK_BLEND:
			continue
		var yk := int(floor(sv[i].y / 0.01))
		var c0 = centre.call(yk)
		if c0 == null:
			continue
		var d := Vector2(sv[i].x, sv[i].z) - (c0 as Vector2)
		var key := Vector2i(yk, _neck_bin(d))
		hprof[key] = minf(hprof.get(key, INF), d.length())
	var moved := 0
	var spared := 0
	for i in sv.size():
		var f := 1.0 - clampf((sv[i].y - cut) / NECK_BLEND, 0.0, 1.0)
		f = f * f * (3.0 - 2.0 * f)
		if f > 0.0:
			var yk := int(floor(sv[i].y / 0.01))
			var c0 = centre.call(yk)
			if c0 != null:
				var d := Vector2(sv[i].x, sv[i].z) - (c0 as Vector2)
				var a := _neck_bin(d)
				var own := INF
				for da in [-1, 0, 1]:
					own = minf(own, hprof.get(Vector2i(yk, (a + da + NECK_BINS) % NECK_BINS), INF))
				var proud := d.length() - own
				if proud > CHIN_PROUD:
					f *= 1.0 - smoothstep(CHIN_PROUD, 2.0 * CHIN_PROUD, proud)
					if f <= 0.0:
						spared += 1
		# Under the collar the neck goes fully onto the body's, NECK_INSET inside, so it can't poke through the shirt.
		var ck := int(floor((atan2(sv[i].z - neck.z, sv[i].x - neck.x) + PI) / TAU * NECK_BINS)) % NECK_BINS
		var inset := 0.0
		if sv[i].y < tops[ck] + 0.005:
			f = 1.0
			inset = NECK_INSET
		if f <= 0.0:
			continue
		# Below the neck-weighted skin (the neck's base) the lowest profile above with this angle stands in.
		var yk := int(floor(sv[i].y / 0.01))
		var c := Vector2.ZERO
		var d := Vector2.ZERO
		var r := 0.0
		var n := 0
		for up in 8:
			if cen.has(yk + up):
				c = cen[yk + up]
				d = Vector2(sv[i].x, sv[i].z) - c
				var a := _neck_bin(d)
				for da in [-1, 0, 1]:
					var key := Vector2i(yk + up, (a + da + NECK_BINS) % NECK_BINS)
					if prof.has(key):
						r += prof[key]
						n += 1
				if n > 0:
					break
		if n == 0 or d.length() < 1e-5:
			continue
		var nd := d.normalized() * lerpf(d.length(), r / n - inset, f)
		sv[i].x = c.x + nd.x
		sv[i].z = c.y + nd.y
		moved += 1
	print("head: cut at %.3f, %d verts blended onto the neck, %d spared (chin); %d verts, %d tris" % [cut, moved, spared,
			sv.size(), sidx.size() / 3])
	var w := _copy_weights(sv, func(i): return hw[i] > 0.3)
	var covered := PackedByteArray()
	covered.resize(bv.size())
	for i in bv.size():
		if hw[i] > 0.3 and bv[i].y > cut + 0.003:
			covered[i] = 1
	var under := _under_headgear(Vector3(neck.x, top - 0.1, body_skull.z))
	return {"pos": sv, "nrm": sn, "bones": w[0], "weights": w[1], "hide": _tris(covered), "under": under,
		"skin_ratio": _skin_ratio(neck, cut, hw)}


## The head's neck skin over the body's (linear, channel by channel) in the band just above the cut, so the model can
## tint the body's remaining skin (the neck under the collar, the wrists) to the head's tone.
func _skin_ratio(neck: Vector3, cut: float, hw: PackedFloat32Array) -> Vector3:
	var lo := cut + 0.01
	var hi := cut + 0.05
	var head_img := o_mat.albedo_texture.get_image()
	if head_img.is_compressed():
		head_img.decompress()
	var head := _mean_skin(head_img, suv, func(i): return sv[i].y > lo and sv[i].y < hi, sv.size())
	var body := (load(BODY) as PackedScene).instantiate()
	var mi: MeshInstance3D = body.find_children("*", "MeshInstance3D", true, false)[0]
	var buv: PackedVector2Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	body.free()
	var body_img := Image.load_from_file(ProjectSettings.globalize_path(BODY_ALBEDO))
	var bod := _mean_skin(body_img, buv, func(i): return hw[i] > 0.3 and bv[i].y > lo and bv[i].y < hi \
			and Vector2(bv[i].x - neck.x, bv[i].z - neck.z).length() < NECK_REACH, bv.size())
	var r := Vector3(head.x / bod.x, head.y / bod.y, head.z / bod.z)
	print("head: neck skin %s vs body %s (linear), ratio %s" % [head, bod, r])
	return r


static func _mean_skin(img: Image, uvs: PackedVector2Array, pick: Callable, n: int) -> Vector3:
	var sum := Vector3.ZERO
	var k := 0
	for i in n:
		if not pick.call(i):
			continue
		var uv := uvs[i]
		var c := img.get_pixel(clampi(int(uv.x * img.get_width()), 0, img.get_width() - 1),
				clampi(int(uv.y * img.get_height()), 0, img.get_height() - 1))
		if c.get_luminance() < 0.15 or c.s < 0.15:
			continue
		c = c.srgb_to_linear()
		sum += Vector3(c.r, c.g, c.b)
		k += 1
	return sum / maxi(k, 1)


## For each headgear and ears part: the head's vertices pulled UNDER_CLEAR inside its inner surface wherever it covers
## them (spherical bins round `c`, the inner surface the nearest part vertex per bin), so a skull or ears wider than the
## base body's stay inside a helmet's shell and a headset's cushions.
func _under_headgear(c: Vector3) -> Dictionary:
	var out := {}
	for q in PartCatalog.all():
		if q.mesh == null or not (q.slots.has("headgear") or q.slots.has("ears")):
			continue
		var qv: PackedVector3Array = q.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var rin := {}
		for v in qv:
			var b := _sph_bin(v - c)
			rin[b] = minf(rin.get(b, INF), (v - c).length())
		var pos := sv.duplicate()
		var moved := 0
		for i in sv.size():
			var d := sv[i] - c
			var b := _sph_bin(d)
			if not rin.has(b):
				continue
			var r := INF
			for da in [-1, 0, 1]:
				for de in [-1, 0, 1]:
					r = minf(r, rin.get(Vector2i((b.x + da + UNDER_AZ) % UNDER_AZ, b.y + de), INF))
			var lim := r - UNDER_CLEAR
			if d.length() > lim and lim > 0.0:
				pos[i] = c + d.normalized() * lim
				moved += 1
		if moved > 0:
			out[String(q.id)] = pos
		print("head under %s: %d verts pulled in" % [q.id, moved])
	return out


const UNDER_CLEAR := 0.003
const UNDER_AZ := 96
const UNDER_EL := 48


func _sph_bin(d: Vector3) -> Vector2i:
	var l := maxf(d.length(), 1e-6)
	var az := int(floor((atan2(d.x, d.z) + PI) / TAU * UNDER_AZ)) % UNDER_AZ
	var el := clampi(int(floor((asin(clampf(d.y / l, -1.0, 1.0)) + PI * 0.5) / PI * UNDER_EL)), 0, UNDER_EL - 1)
	return Vector2i(az, el)


## Over the skull band below `crown` (metres / scale): (half-width, middle x, middle z).
func _skull(p: PackedVector3Array, take: Callable, crown: float, scale: float) -> Vector3:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for i in p.size():
		var dy := (crown - p[i].y) * scale
		if dy >= SKULL_BAND.x and dy <= SKULL_BAND.y and take.call(i):
			lo = Vector2(minf(lo.x, p[i].x), minf(lo.y, p[i].z))
			hi = Vector2(maxf(hi.x, p[i].x), maxf(hi.y, p[i].z))
	return Vector3(0.5 * (hi.x - lo.x), 0.5 * (hi.x + lo.x), 0.5 * (hi.y + lo.y))


func _neck_bin(d: Vector2) -> int:
	return int(floor((atan2(d.y, d.x) + PI) / TAU * NECK_BINS)) % NECK_BINS