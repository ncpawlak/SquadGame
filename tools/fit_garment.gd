extends SceneTree
## Fits a Meshy upper-body garment (a static, closed, roughly T-posed shirt in its own units, facing +Z like the body) onto
## the undressed base body and skins it to the body's skeleton, so it plays every clip with the body.
##   godot --headless --path . --script res://tools/fit_garment.gd -- <garment.fbx> <part id> [slot ...]
## Writes assets/characters/parts/<folder>/<part id>.res (folder by the first slot: SoldierPart.folder_for), plus
## <part id>_albedo.jpg and <part id>_normal.jpg (2048). The .res is an
## ArrayMesh in the body's skin space (bones = the body Skin's bind indices, 4 weights) with the metas
##   "hide_body"  PackedInt32Array, the body triangles it covers (the model drops them so skin never pokes through)
##   "sleeve_u"   PackedFloat32Array per vertex: 0 at the shoulder joint, 1 at the cuff, -1 on the torso (for cut variants)
##   "leg_u"      (trousers instead of sleeve_u) 0 just below the crotch, 1 at the cuff, -1 on the seat (for shorts)
##   "tuck"       (boots) {legs part id: PackedVector3Array}: each fitted trousers' vertices with the legs bloused over
##                the shafts, swapped in by OutfitAssembler when both are worn (fit trousers first; refit boots after)
##   "tuck_hide"  (boots) {legs part id: PackedInt32Array}: more body triangles to drop when those are bloused
## and <part id>.tres, its SoldierPart (slots: the args after the id, else by kind: top = torso + both sleeves, trousers
## = legs, boots = feet, helmet = headgear; covers from BodyRegions). Refitting keeps the .tres's hand-set fields.
## Boots (a part id containing "boot") are placed rigidly per foot (scale, heading, sole on the ground) and never pushed
## out, so the leather keeps its modelled shape.
## A helmet (id containing "helmet") is rigid on the Head bone: the chin strap is cut off, and it is scaled, pitched and
## seated (lowered until the liner meets the skull) so the front rim stays above the brow; the scalp under it is hidden.
## `asis=<k>`: a garment cut from a Meshy part split of the dressed base body (already in the body's frame, feet at
## y = 0) is only scaled by k, pushed out and skinned, e.g. the split vest:
##   -- vest.glb vest_plate_carrier_split asis=1.0165 vest
## New textures need an import before the .tres can point at
## them: godot --headless --path . --import, then -- --part <part id> to refresh the .tres.
## Steps: cut the caps Meshy closes the neck, hem and cuffs with; scale the torso (one vertical scale, then width and
## depth slice by slice to the body's); map each sleeve along the arm (shoulder joint -> elbow -> wrist, thickness to the
## arm's, folds kept); blend the two over the shoulder; push anything inside the body out; copy the nearest body
## points' skin weights; mark the body triangles under it.

const BODY := "res://assets/characters/soldier/soldier_base_body.scn"
const BODY_ALBEDO := "res://assets/characters/soldier/soldier_base_body_albedo.jpg"
## Output folder: SoldierPart.folder_for the part's first slot.
var out := ""
var slots := PackedStringArray()
## Room between the body and the cloth (metres): the slice fit's ease and the push-out's minimum clearance.
const EASE := 0.018
const ARM_EASE := 0.012
const CLEAR := 0.012
## Collar top above the neck joint, and the cuff short of the wrist joint (metres).
const COLLAR_ABOVE_NECK := 0.05
const CUFF_SHORT := SeamRings.CUFF_SHORT
## Body vertices with cloth straight over them (within HIDE_DIST, off the normal by under HIDE_LATERAL) and this far from
## an opening are hidden.
const HIDE_DIST := 0.06
const HIDE_LATERAL := 0.015
const HIDE_RIM := 0.015
## The hem hangs loose, so more body is kept under it (you see up under it from low cameras).
const HIDE_HEM := 0.09
## Trousers: body kept this far below the lowest point of the waistband's (uneven) top edge.
const HIDE_WAIST := 0.03
## Tops: the neck is split into this many directions round the collar; body this far below the collar lip is hidden.
const COLLAR_BINS := 32
const COLLAR_BAND := 0.08

var sv := PackedVector3Array()    # garment
var sn := PackedVector3Array()
var suv := PackedVector2Array()
var sidx := PackedInt32Array()
var bv := PackedVector3Array()    # body
var bn := PackedVector3Array()
var bb := PackedInt32Array()
var bw := PackedFloat32Array()
var bper := 8
var barm := PackedFloat32Array()  # body arm weight, signed by side (+ left / +x, - right)
var bfinger := PackedFloat32Array()
var bleg := PackedFloat32Array()  # body leg weight, signed by side like barm
var leg_bind := PackedInt32Array()   # body skin binds of the legs; a top hangs from the hips, never the thighs
var hips_bind := -1
var bottom_wear := false   # trousers (two legs, waist on top) rather than a top
var boots := false         # a pair of boots (name contains "boot"): two separate pieces, open at the shaft tops
var helmet := false        # a helmet (name contains "helmet"): one rigid piece on the Head bone, open underneath
var head_bind := -1
## Top options (after the part id): `cuff=<SeamRings.ARM ring>` ends the sleeves there instead of at the wrist (a short-
## sleeved T-shirt: `cuff=mid_bicep`); `sleeveless` fits a vest or tank top, torso only, with open armholes.
## `cuff=auto` keeps the sleeve at the torso's scale instead, its cuff clamped between mid_bicep and above_elbow.
var cuff := ""
var sleeve_k := 1.0
var sleeveless := false
## Set when a sleeveless garment's armholes are joined to its neck in one top rim (_fit).
var strap_armholes := false
## `asis=<k>`: the garment was modelled on the base body itself (a Meshy part split of the dressed body), so it already
## sits right: it is only scaled by k (the body's height over the source figure's) with its feet at the body's feet,
## then pushed out and skinned. Sleeveless only; worn like a strapped carrier (VEST_CLEAR, hides no skin).
var asis := 0.0
## Such a vest (a plate carrier) is sized at the chest this far below the armpit, with this much room for the shirt.
const VEST_CHEST_BELOW := 0.12
const VEST_EASE := 0.025
const VEST_BACK_EASE := 0.05       # the back plate's outside this far off the back, clear of its own liner
const VEST_SIDE_EASE := 0.025      # the carrier's sides this far off the torso
const VEST_WIDTH_BIN := 0.02
const VEST_WIDTH_MIN := 0.25
const VEST_WIDTH_KEEP := 0.75     # of the torso's half-width: the carrier's middle that keeps its modelled width
const VEST_CLEAR := 0.03           # a carrier stands this far off the skin: its padded liner rides over the shirt
## `hollow`: the garment is a closed double wall (outer and inner cloth joined round its openings) rather than capped;
## the inner wall is stripped by casting rays (_strip_inner) instead of cutting caps.
var hollow := false
const SLEEVE_EASE := 0.03
const SLEEVE_TAKE_MIN := 0.6
## `rigid` (tops): keep the modelled shape: uniform scale plus a whole-sleeve turn at each shoulder (_fit_rigid) instead
## of the slice-by-slice torso fit and the sleeves remapped along the arm.
var rigid := false
## `shell` (tops): the garment is a shell tools/export_shell.gd cut from the base body (offset along its normals) and
## Meshy only retextured, so its geometry is unchanged: every vertex takes its source body vertex's skin weights as is
## (_fit_shell), and the cut's saw-tooth rims are smoothed. No scaling, sleeve turns or push-out.
var shell := false
## `tex=<file>` (with `shell`): take the textures from another Meshy-textured shell. Shells keep the body's UVs, so a
## texture made on one cut fits a later, larger cut of the same garment (Meshy pads the unused UV space with the
## cloth's colour, so the newly covered areas get that).
var tex_from := ""
## `match=<part id>`: colour-match the albedo to that part's fabric (_match_albedo), so pieces of different garments
## textured in separate Meshy runs can be worn side by side. Also `-- --match <part id> <reference part id>` for a part
## already imported (rewrites its albedo jpg; then --import).
var match_to := ""
## `side=L|R` (with `shell`): keep only that side's half (+x is the left) of a two-piece shell (gloves, wrist bands).
var side_only := 0
## Albedo pixels darker than this (linear luminance) are padding or deep creases, left out of the fabric's mean colour.
const MATCH_FLOOR := 0.01
const SHELL_SNAP := 0.003
## A helmet shell's hardware (tools/shell_extras.gd) is packed right of export_shell.gd's HELMET_UV_SPLIT: rigid on the
## Head however close it comes to where the dome would sit over some skin.
const SHELL_HARDWARE_U := 0.6
const SHELL_RIM_PASSES := 4
const SHELL_OVER := 0.004
const SHELL_OVER_FADE := 0.04
var sk: Skeleton3D
var body_mi: MeshInstance3D
var weld := PackedInt32Array()   # garment vertex -> the first vertex at the same place (UV seams split vertices)


func _weld() -> void:
	var seen := {}
	weld.resize(sv.size())
	for i in sv.size():
		var key := Vector3i((sv[i] * 20000.0).round())
		if not seen.has(key):
			seen[key] = i
		weld[i] = seen[key]


func _ekey(i: int, j: int) -> Vector2i:
	var a := weld[i]
	var b := weld[j]
	return Vector2i(mini(a, b), maxi(a, b))


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 3 and args[0] == "--match":
		var part := PartCatalog.get_part(StringName(args[1]))
		if part == null or part.albedo == null:
			printerr("no part %s with an albedo" % args[1])
			quit(1)
			return
		var path := ProjectSettings.globalize_path(part.albedo.resource_path)
		var img := Image.load_from_file(path)
		if not _match_albedo(img, args[2]):
			quit(1)
			return
		img.save_jpg(path, 0.9)
		print("saved ", path, ": run --import")
		quit()
		return
	if args.size() >= 2 and args[0] == "--part":
		# Refresh a fitted part's .tres only (after --import brings in new textures).
		var id: String = args[1]
		var found := PartCatalog.get_part(StringName(id))
		slots = PackedStringArray(args.slice(2)) if args.size() > 2 else found.slots if found != null else PackedStringArray()
		if slots.is_empty():
			printerr("no part %s: give its slots" % id)
			quit(1)
			return
		out = SoldierPart.folder_for(slots[0])
		helmet = id.to_lower().contains("helmet")
		boots = not helmet and id.to_lower().contains("boot")
		_load_body()
		_write_part(id)
		quit()
		return
	if args.size() < 2:
		printerr("usage: -- <garment.fbx> <part id> [slot ...]   or   -- --part <part id> [slot ...]")
		quit(1)
		return
	var mat := _load_garment(args[0].replace("\\", "/"))
	shell = "shell" in args.slice(2)
	var id_l := (args[1] as String).to_lower()
	# A shell is fitted by its body source alone; its kind (for the default slots) comes from the id.
	helmet = id_l.contains("helmet") and not shell
	boots = not helmet and not shell and id_l.contains("boot")
	bottom_wear = not boots and not helmet and (id_l.contains("pant") or id_l.contains("trouser") if shell else _is_bottom())
	var kind := "helmet" if helmet or shell and id_l.contains("helmet") else "boots" if boots else "bottom" if bottom_wear else "top"
	print("garment kind: ", kind)
	var rest := PackedStringArray()
	for a in args.slice(2):
		if a.begins_with("cuff="):
			cuff = a.trim_prefix("cuff=")
		elif a == "sleeveless":
			sleeveless = true
		elif a.begins_with("asis="):
			asis = float(a.trim_prefix("asis="))
			sleeveless = true
			strap_armholes = true
		elif a == "hollow":
			hollow = true
		elif a == "rigid":
			rigid = true
		elif a == "shell":
			shell = true
		elif a.begins_with("tex="):
			tex_from = a.trim_prefix("tex=").replace("\\", "/")
		elif a.begins_with("match="):
			match_to = a.trim_prefix("match=")
		elif a.begins_with("side="):
			side_only = 1 if a.trim_prefix("side=").to_upper() == "L" else -1
		else:
			rest.append(a)
	if rest.is_empty() and sleeveless:
		rest = PackedStringArray(["torso"])
	slots = rest if not rest.is_empty() else SoldierPart.default_slots(kind)
	out = SoldierPart.folder_for(slots[0])
	_load_body()
	if helmet:
		var hf := _fit_helmet()
		var hb := PackedInt32Array()
		var hw := PackedFloat32Array()
		for i in sv.size():
			hb.append_array([head_bind, 0, 0, 0])
			hw.append_array([1.0, 0.0, 0.0, 0.0])
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
		_save(args[1], hf, [hb, hw], hf["hide"])
		_textures(args[1], mat)
		_write_part(args[1])
		quit()
		return
	if shell:
		if side_only != 0:
			_keep_side(side_only)
		_weld()
		var sf := _fit_shell()
		if sf.is_empty():
			quit(1)
			return
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
		_save(args[1], sf, sf["weights"], _hide(sf) if _shell_top() else _shell_hide(sf))
		if tex_from != "":
			mat = _load_garment(tex_from)
		_textures(args[1], mat)
		_write_part(args[1])
		quit()
		return
	if hollow:
		await _strip_inner()
	if asis > 0.0:
		_weld()
	else:
		_cut_caps()
	var fit := _fit_asis() if asis > 0.0 else _fit_boots() if boots else _fit_bottom() if bottom_wear else _fit()
	if bottom_wear:
		_tame_hem(fit, true, WAIST_BAND)
	elif not boots and asis <= 0.0:
		_tame_hem(fit)
	_push_out(fit)
	if bottom_wear:
		_snug_waist(fit)
	var weights := _weights(fit)
	# A strapped carrier rides over the shirt, pushed clear of the body, so it hides no skin (its strap gaps would
	# otherwise show holes).
	var hide := PackedInt32Array() if strap_armholes else _hide(fit)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	var name: String = args[1]
	_save(name, fit, weights, hide)
	_textures(name, mat)
	_write_part(name)
	quit()


func _global(n: Node) -> Transform3D:
	var t := Transform3D()
	while n != null:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


func _load_garment(path: String) -> StandardMaterial3D:
	var doc: GLTFDocument = GLTFDocument.new() if path.get_extension().to_lower() == "glb" else FBXDocument.new()
	var st: GLTFState = GLTFState.new() if path.get_extension().to_lower() == "glb" else FBXState.new()
	if doc.append_from_file(path, st) != OK:
		printerr("cannot read ", path)
		quit(1)
	var root := doc.generate_scene(st)
	var mi: MeshInstance3D = root.find_children("*", "MeshInstance3D", true, false)[0]
	var xf := _global(mi)
	var a := mi.mesh.surface_get_arrays(0)
	sv = a[Mesh.ARRAY_VERTEX]
	sn = a[Mesh.ARRAY_NORMAL]
	suv = a[Mesh.ARRAY_TEX_UV]
	sidx = a[Mesh.ARRAY_INDEX]
	for i in sv.size():
		sv[i] = xf * sv[i]
		sn[i] = (xf.basis * sn[i]).normalized()
	print("garment: %d verts, %d tris, %s" % [sv.size(), sidx.size() / 3, _aabb(sv)])
	return mi.mesh.surface_get_material(0) as StandardMaterial3D


## Trousers: nothing near the middle (x = 0) at the bottom, where a top's hem runs straight across.
func _is_bottom() -> bool:
	var b := _aabb(sv)
	for v in sv:
		if v.y < b.position.y + 0.1 * b.size.y and absf(v.x - b.get_center().x) < 0.03 * b.size.x:
			return false
	return true


func _aabb(p: PackedVector3Array) -> AABB:
	var b := AABB(p[0], Vector3.ZERO)
	for v in p:
		b = b.expand(v)
	return b


func _load_body() -> void:
	var body := (load(BODY) as PackedScene).instantiate()
	sk = body.find_children("*", "Skeleton3D", true, false)[0]
	var mi: MeshInstance3D = sk.find_children("*", "MeshInstance3D", false, false)[0]
	body_mi = mi
	var a := mi.mesh.surface_get_arrays(0)
	bv = a[Mesh.ARRAY_VERTEX]
	bn = a[Mesh.ARRAY_NORMAL]
	bb = a[Mesh.ARRAY_BONES]
	bw = a[Mesh.ARRAY_WEIGHTS]
	bper = bb.size() / bv.size()
	var skin: Skin = mi.skin
	var side := {}
	var leg_side := {}
	var finger := {}
	for i in skin.get_bind_count():
		var n := skin.get_bind_name(i)
		if n == "":
			n = sk.get_bone_name(skin.get_bind_bone(i))
		if (n.contains("Arm") or n.contains("Hand")) and not n.contains("Shoulder"):
			side[i] = 1.0 if n.contains("Left") else -1.0
		if n.contains("Hand") and not n.ends_with("Hand"):
			finger[i] = true
		if n.contains("Leg") or n.contains("Foot") or n.contains("Toe"):
			leg_bind.append(i)
			leg_side[i] = 1.0 if n.contains("Left") else -1.0
		if n.ends_with("Hips"):
			hips_bind = i
		if n.ends_with("Head"):
			head_bind = i
	barm.resize(bv.size())
	bleg.resize(bv.size())
	bfinger.resize(bv.size())
	for i in bv.size():
		var s := 0.0
		var l := 0.0
		var f := 0.0
		for k in bper:
			s += bw[i * bper + k] * side.get(bb[i * bper + k], 0.0)
			l += bw[i * bper + k] * leg_side.get(bb[i * bper + k], 0.0)
			if finger.has(bb[i * bper + k]):
				f += bw[i * bper + k]
		barm[i] = s
		bleg[i] = l
		bfinger[i] = f


func _bone(n: String) -> Vector3:
	return sk.get_bone_global_rest(sk.find_bone("mixamorig_" + n)).origin


# --- caps ---------------------------------------------------------------------------------------------------------

## Meshy closes every opening. Flood from the outermost face at each opening (top, bottom, both ends) across faces facing
## the same way, and drop them.
func _cut_caps() -> void:
	_weld()
	var nt := sidx.size() / 3
	var fn := PackedVector3Array()
	var fc := PackedVector3Array()
	fn.resize(nt)
	fc.resize(nt)
	var edge := {}
	for t in nt:
		var a := sv[sidx[t * 3]]
		var b := sv[sidx[t * 3 + 1]]
		var c := sv[sidx[t * 3 + 2]]
		fn[t] = (b - a).cross(c - a).normalized()
		fc[t] = (a + b + c) / 3.0
		for k in 3:
			var key := _ekey(sidx[t * 3 + k], sidx[t * 3 + (k + 1) % 3])
			if not edge.has(key):
				edge[key] = []
			edge[key].append(t)
	# Godot's FBX import winds triangles clockwise: flip so the normals point out, like the vertex normals.
	var agree := 0.0
	for t in mini(nt, 2000):
		agree += fn[t].dot(sn[sidx[t * 3]])
	if agree < 0.0:
		for t in nt:
			fn[t] = -fn[t]
	# [direction, side of x the seed must be on (0 = either)]
	var seeds := {"top": [Vector3.UP, 0], "bottom": [Vector3.DOWN, 0], "left": [Vector3.RIGHT, 0], "right": [Vector3.LEFT, 0]}
	if hollow:
		seeds = {}
	elif sleeveless:
		# The outermost faces at the sides are the torso's own flanks; armhole caps, if any, go with the inner shell.
		seeds = {"top": [Vector3.UP, 0], "bottom": [Vector3.DOWN, 0]}
	if bottom_wear:
		var cx := _aabb(sv).get_center().x
		seeds = {"waist": [Vector3.UP, 0], "cuff L": [Vector3.DOWN, 1], "cuff R": [Vector3.DOWN, -1]}
		for t in nt:
			fc[t].x -= cx
	if boots:
		var cx := _aabb(sv).get_center().x
		seeds = {"top L": [Vector3.UP, 1], "top R": [Vector3.UP, -1]}
		for t in nt:
			fc[t].x -= cx
	var drop := {}
	for s in seeds:
		var dir: Vector3 = seeds[s][0]
		var on: int = seeds[s][1]
		var best := -1
		for t in nt:
			if on != 0 and fc[t].x * on <= 0.0:
				continue
			if best < 0 or fc[t].dot(dir) > fc[best].dot(dir):
				best = t
		var axis := fn[best]
		var stack := [best]
		var n := 0
		while not stack.is_empty():
			var t: int = stack.pop_back()
			if drop.has(t) or fn[t].dot(axis) < 0.55:
				continue
			drop[t] = true
			n += 1
			for k in 3:
				for u in edge[_ekey(sidx[t * 3 + k], sidx[t * 3 + (k + 1) % 3])]:
					if not drop.has(u):
						stack.append(u)
		print("cap %-6s %4d tris  axis %s  at %s" % [s, n, axis, fc[best]])
	var keep := PackedInt32Array()
	for t in nt:
		if not drop.has(t):
			keep.append_array([sidx[t * 3], sidx[t * 3 + 1], sidx[t * 3 + 2]])
	sidx = keep
	sidx = _outer_shell(sidx)
	# Drop the vertices only the caps used.
	var used := PackedInt32Array()
	used.resize(sv.size())
	used.fill(-1)
	var nv := PackedVector3Array()
	var nn := PackedVector3Array()
	var nu := PackedVector2Array()
	for k in sidx.size():
		var i := sidx[k]
		if used[i] < 0:
			used[i] = nv.size()
			nv.append(sv[i])
			nn.append(sn[i])
			nu.append(suv[i])
		sidx[k] = used[i]
	sv = nv
	sn = nn
	suv = nu
	_weld()
	var loops := _rims()
	print("after caps: %d verts, %d tris, %d open rims" % [sv.size(), sidx.size() / 3, loops.size()])
	for l in loops:
		var b := AABB(sv[l[0]], Vector3.ZERO)
		for i in l:
			b = b.expand(sv[i])
		print("  rim %3d verts  centre %s  size %s" % [l.size(), b.get_center(), b.size])


## A hollow garment: each face casts rays out along its normal (and four tilted HOLLOW_TILT off it); one whose rays
## mostly hit the garment again faces its inside (the inner wall), and goes.
const HOLLOW_TILT := 0.6


func _strip_inner() -> void:
	var faces := PackedVector3Array()
	for k in sidx:
		faces.append(sv[k])
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	root.add_child(body)
	await physics_frame
	await physics_frame
	var space := root.get_world_3d().direct_space_state
	var size := _aabb(sv).get_longest_axis_size()
	var q := PhysicsRayQueryParameters3D.new()
	var nt := sidx.size() / 3
	var outer := PackedByteArray()
	outer.resize(nt)
	# Sleeveless: rays from a strap's inner side escape through the open neck, so instead a face is outer when its normal
	# points away from the torso's vertical axis (the middle of its slice). Sleeved tops do the same, and a face out on a
	# sleeve is judged against the sleeve's own axis (the middle of its x slice): rays from a short, wide sleeve's inner
	# wall escape through its cuff just as easily.
	var mid := {}
	var smid := {}
	var half := 0.0
	var radial := not bottom_wear and not boots and not helmet
	if radial:
		var lo := INF
		var hi := -INF
		for p in sv:
			lo = minf(lo, p.y)
			hi = maxf(hi, p.y)
		for p in sv:
			if p.y < lo + 0.4 * (hi - lo):
				half = maxf(half, absf(p.x))
		var armpit := INF
		if not sleeveless:
			for p in sv:
				if absf(p.x) > half + 0.03 and absf(p.x) < half + 0.06:
					armpit = minf(armpit, p.y)
		else:
			half = INF
		var cnt := {}
		var lo3 := {}
		var hi3 := {}
		for p in sv:
			if absf(p.x) <= half:
				var k := int(floor(p.y / 0.02))
				mid[k] = mid.get(k, Vector2.ZERO) + Vector2(p.x, p.z)
				cnt[k] = cnt.get(k, 0) + 1
			elif p.y > armpit - 0.02:
				var k := int(floor(p.x / 0.02))
				lo3[k] = (lo3.get(k, p) as Vector3).min(p)
				hi3[k] = (hi3.get(k, p) as Vector3).max(p)
		for k in mid:
			mid[k] /= cnt[k]
		for k in lo3:
			smid[k] = Vector2((lo3[k].y + hi3[k].y) * 0.5, (lo3[k].z + hi3[k].z) * 0.5)
	for t in nt:
		var a := sv[sidx[t * 3]]
		if radial:
			var cc := (a + sv[sidx[t * 3 + 1]] + sv[sidx[t * 3 + 2]]) / 3.0
			var nn := sn[sidx[t * 3]] + sn[sidx[t * 3 + 1]] + sn[sidx[t * 3 + 2]]
			if absf(cc.x) > half and smid.has(int(floor(cc.x / 0.02))):
				var r := Vector2(cc.y, cc.z) - (smid[int(floor(cc.x / 0.02))] as Vector2)
				var h := Vector2(nn.y, nn.z)
				if h.length() > absf(nn.x) * 0.6:
					outer[t] = 1 if h.dot(r) > 0.0 else 0
					continue
			elif mid.has(int(floor(cc.y / 0.02))):
				var r := Vector2(cc.x, cc.z) - (mid[int(floor(cc.y / 0.02))] as Vector2)
				var h := Vector2(nn.x, nn.z)
				if h.length() > absf(nn.y) * 0.6:
					outer[t] = 1 if h.dot(r) > 0.0 else 0
					continue
		var c := (a + sv[sidx[t * 3 + 1]] + sv[sidx[t * 3 + 2]]) / 3.0
		var n := (sn[sidx[t * 3]] + sn[sidx[t * 3 + 1]] + sn[sidx[t * 3 + 2]]).normalized()
		var u := n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
		var v := n.cross(u)
		var out := 0
		for d in [n, n + u * HOLLOW_TILT, n - u * HOLLOW_TILT, n + v * HOLLOW_TILT, n - v * HOLLOW_TILT]:
			q.from = c + n * 0.002 * size
			q.to = c + (d as Vector3).normalized() * 2.0 * size
			if space.intersect_ray(q).is_empty():
				out += 1
		outer[t] = 1 if out >= 2 else 0
	body.queue_free()
	# Thin parts (a tank top's straps) get stray faces wrong both ways: each face goes with the majority of itself and
	# its edge neighbours, twice over.
	_weld()
	var by_edge := {}
	for t in nt:
		for k in 3:
			by_edge.get_or_add(_ekey(sidx[t * 3 + k], sidx[t * 3 + (k + 1) % 3]), []).append(t)
	for it in 2:
		var nxt := outer.duplicate()
		for t in nt:
			var votes := int(outer[t])
			var n := 1
			for k in 3:
				for u in by_edge[_ekey(sidx[t * 3 + k], sidx[t * 3 + (k + 1) % 3])]:
					if u != t:
						votes += outer[u]
						n += 1
			nxt[t] = 1 if votes * 2 > n else 0
		outer = nxt
	var keep := PackedInt32Array()
	for t in nt:
		if outer[t]:			keep.append_array([sidx[t * 3], sidx[t * 3 + 1], sidx[t * 3 + 2]])
	var before := sidx.size() / 3
	_compact(keep)
	print("hollow: kept the outer wall, %d -> %d tris" % [before, sidx.size() / 3])

## Meshy builds cloth as a thick shell; once the rims joining them are cut, the outer and inner surfaces come apart.
## Keep the biggest piece (the outer surface): the inner one would only sit inside the body.
func _outer_shell(idx: PackedInt32Array) -> PackedInt32Array:
	var nt := idx.size() / 3
	var by_edge := {}
	for t in nt:
		for k in 3:
			var key := _ekey(idx[t * 3 + k], idx[t * 3 + (k + 1) % 3])
			if not by_edge.has(key):
				by_edge[key] = []
			by_edge[key].append(t)
	var comp := PackedInt32Array()
	comp.resize(nt)
	comp.fill(-1)
	var areas := []
	for s in nt:
		if comp[s] >= 0:
			continue
		var c := areas.size()
		var area := 0.0
		var stack := [s]
		comp[s] = c
		while not stack.is_empty():
			var t: int = stack.pop_back()
			var a := sv[idx[t * 3]]
			area += (sv[idx[t * 3 + 1]] - a).cross(sv[idx[t * 3 + 2]] - a).length() * 0.5
			for k in 3:
				for u in by_edge[_ekey(idx[t * 3 + k], idx[t * 3 + (k + 1) % 3])]:
					if comp[u] < 0:
						comp[u] = c
						stack.append(u)
		areas.append(area)
	# Boots keep the biggest piece on each side of x (one per boot).
	var side := []
	side.resize(areas.size())
	side.fill(0)
	if boots:
		var cx := _aabb(sv).get_center().x
		for t in nt:
			side[comp[t]] = 1 if sv[idx[t * 3]].x > cx else -1
	var best := {}
	for c in areas.size():
		if not best.has(side[c]) or areas[c] > areas[best[side[c]]]:
			best[side[c]] = c
	var keep: Array = best.values()
	print("pieces after cutting caps (area): ", areas.map(func(a): return snappedf(a, 0.001)), " keeping ", keep)
	var out := PackedInt32Array()
	for t in nt:
		if comp[t] in keep:
			out.append_array([idx[t * 3], idx[t * 3 + 1], idx[t * 3 + 2]])
	return out


## Boundary vertex loops (each a PackedInt32Array, unordered).
func _rims() -> Array:
	var count := {}
	for t in sidx.size() / 3:
		for k in 3:
			var key := _ekey(sidx[t * 3 + k], sidx[t * 3 + (k + 1) % 3])
			count[key] = count.get(key, 0) + 1
	var adj := {}
	for key in count:
		if count[key] == 1:
			if not adj.has(key.x):
				adj[key.x] = []
			if not adj.has(key.y):
				adj[key.y] = []
			adj[key.x].append(key.y)
			adj[key.y].append(key.x)
	var seen := {}
	var loops := []
	for s in adj:
		if seen.has(s):
			continue
		var loop := PackedInt32Array()
		var stack := [s]
		while not stack.is_empty():
			var x: int = stack.pop_back()
			if seen.has(x):
				continue
			seen[x] = true
			loop.append(x)
			stack.append_array(adj[x])
		if loop.size() >= 8:
			loops.append(loop)
	return loops


# --- fit ----------------------------------------------------------------------------------------------------------

class Sleeve:
	var pts := PackedVector3Array()   # garment centre line, shoulder joint first
	var len_s := 0.0
	var body := PackedVector3Array()  # shoulder joint, elbow, wrist
	var len_b := 0.0
	var root_r := 0.0
	var ratio := PackedFloat32Array() # radial scale per u bin
	var u_end := 1.0                  # the cuff's place on the whole arm chain (SeamRings), for sleeve_u


const UBINS := 20
const YBIN := 0.01


## `asis` garments: one uniform scale, feet to the body's feet (the source figure stands at y = 0, centred, facing +Z).
func _fit_asis() -> Dictionary:
	var floor_y := INF
	for v in bv:
		floor_y = minf(floor_y, v.y)
	var out := PackedVector3Array()
	var nrm := PackedVector3Array()
	var w_arm := PackedFloat32Array()
	var u_of := PackedFloat32Array()
	for i in sv.size():
		out.append(sv[i] * asis + Vector3(0.0, floor_y, 0.0))
		nrm.append(sn[i])
		w_arm.append(0.0)
		u_of.append(-1.0)
	print("as is: scale %.4f, body floor %.3f -> %s" % [asis, floor_y, _aabb(out)])
	return {"pos": out, "nrm": nrm, "w_arm": w_arm, "u": u_of}


func _fit() -> Dictionary:
	var top := -INF
	var bottom := INF
	var reach := 0.0
	for v in sv:
		top = maxf(top, v.y)
		bottom = minf(bottom, v.y)
		reach = maxf(reach, absf(v.x))
	# Torso half-width: the widest point of the lower 40 %. Armpit: the lowest point just outside it.
	var half := 0.0
	for v in sv:
		if v.y < bottom + 0.4 * (top - bottom):
			half = maxf(half, absf(v.x))
	var armpit := INF
	if sleeveless:
		# The armholes: open rims off the middle (the collar and hem are centred); the armpit is their lowest point.
		var rims := _rims()
		for loop in rims:
			var c := Vector3.ZERO
			for i in loop:
				c += sv[i] / loop.size()
			if absf(c.x) > 0.3 * half:
				for i in loop:
					armpit = minf(armpit, sv[i].y)
		if armpit == INF:
			# Armholes joined to the neck in one top rim (a plate carrier's shoulder straps): its lowest off-centre point.
			for loop in rims:
				var c := Vector3.ZERO
				for i in loop:
					c += sv[i] / loop.size()
				if c.y > (top + bottom) * 0.5:
					for i in loop:
						if absf(sv[i].x) > 0.5 * half:
							armpit = minf(armpit, sv[i].y)
							strap_armholes = true
	else:
		for v in sv:
			if absf(v.x) > half + 0.03 and absf(v.x) < half + 0.06:
				armpit = minf(armpit, v.y)
	var b_armpit := INF
	var j := _bone("LeftArm")
	for i in bv.size():
		if barm[i] > 0.5 and bv[i].x < j.x + 0.05:
			b_armpit = minf(b_armpit, bv[i].y)
	b_armpit -= 0.02
	var b_collar := _bone("Neck").y + COLLAR_ABOVE_NECK
	var kv := (b_collar - b_armpit) / (top - armpit)
	print("garment top %.3f armpit %.3f bottom %.3f half %.3f reach %.3f -> vertical scale %.3f, hem at %.3f" % [
			top, armpit, bottom, half, reach, kv, b_armpit + (bottom - armpit) * kv])

	if rigid:
		return _fit_rigid(top, bottom, half, armpit, reach, b_armpit, kv)
	sleeve_k = kv
	var sleeves := {}
	for side in [1, -1]:
		if not sleeveless:
			sleeves[side] = _sleeve(side, half, armpit, reach)
	var w_arm := PackedFloat32Array()
	var u_of := PackedFloat32Array()
	w_arm.resize(sv.size())
	u_of.resize(sv.size())
	var proj := []
	proj.resize(sv.size())
	for i in sv.size():
		var p := sv[i]
		if sleeveless:
			u_of[i] = -1.0
			continue
		var sl: Sleeve = sleeves[1 if p.x >= 0.0 else -1]
		var c := _closest(sl.pts, p)
		proj[i] = c
		var s: float = c[0]
		var dist := (p - (c[1] as Vector3)).length()
		var w := smoothstep(-0.03, 0.05, s) * (1.0 - smoothstep(1.3 * sl.root_r, 1.8 * sl.root_r, dist))
		if s < 0.0 and p.y < armpit:
			w = 0.0
		w_arm[i] = w
		u_of[i] = clampf(s / sl.len_s, 0.0, 1.0) * sl.u_end if w > 0.5 else -1.0

	# Torso slices: garment (torso part) by its own y, body (torso vertices) by body y.
	var g := _slices(sv, func(i): return w_arm[i] < 0.5, bottom, top, YBIN)
	var b := _slices(bv, func(i): return absf(barm[i]) < 0.5, b_armpit + (bottom - armpit) * kv - 0.05, b_collar + 0.05, YBIN)
	var out := PackedVector3Array()
	var nrm := PackedVector3Array()
	out.resize(sv.size())
	nrm.resize(sv.size())
	for side in sleeves:
		_arm_ratio(sleeves[side], w_arm, side, barm, ARM_EASE)
	for i in sv.size():
		var p := sv[i]
		var n := sn[i]
		var tp := p
		var tn := n
		if w_arm[i] < 1.0:
			var y := b_armpit + (p.y - armpit) * kv
			var gs: Vector4 = _slice_at(g, p.y)
			var bs: Vector4 = _slice_at(b, y)
			var kx := (bs.x + EASE) / maxf(gs.x, 0.01)
			var kz := ((bs.w - bs.z) * 0.5 + EASE) / maxf((gs.w - gs.z) * 0.5, 0.01)
			var gz := (gs.z + gs.w) * 0.5
			var bz := (bs.z + bs.w) * 0.5
			tp = Vector3(p.x * kx, y, bz + (p.z - gz) * kz)
			tn = Vector3(n.x / kx, n.y / kv, n.z / kz).normalized()
		var ap := tp
		var an := tn
		if w_arm[i] > 0.0:
			var sl: Sleeve = sleeves[1 if p.x >= 0.0 else -1]
			var c: Array = proj[i]
			var u: float = c[0] / sl.len_s
			var ts: Vector3 = c[2]
			var off: Vector3 = p - (c[1] as Vector3)
			off -= ts * off.dot(ts)
			var at := _along(sl.body, u * sl.len_b)
			var tb: Vector3 = at[1]
			var r := Quaternion(ts, tb)
			var kr := sl.ratio[clampi(int(u * UBINS), 0, UBINS - 1)]
			ap = (at[0] as Vector3) + r * (off * kr)
			var npar := ts * n.dot(ts)
			var kl := sl.len_b / sl.len_s
			an = (r * (npar / kl + (n - npar) / kr)).normalized()
		out[i] = tp.lerp(ap, w_arm[i])
		nrm[i] = tn.lerp(an, w_arm[i]).normalized()
	return {"pos": out, "nrm": nrm, "w_arm": w_arm, "u": u_of}


## `rigid` tops: the garment keeps its modelled shape. One uniform scale (the larger of what the collar-to-armpit height
## and the chest's width and depth need), centred on the chest; each sleeve is then turned as a whole about the body's
## shoulder joint onto the upper arm's direction, the turn fading in across the shoulder so nothing folds.
func _fit_rigid(top: float, bottom: float, half: float, armpit: float, reach: float, b_armpit: float,
		kv: float) -> Dictionary:
	var g_lo := Vector3(INF, INF, INF)
	var g_hi := -g_lo
	for v in sv:
		if absf(v.y - armpit) < 0.05 and absf(v.x) < half:
			g_lo = g_lo.min(v)
			g_hi = g_hi.max(v)
	var b_lo := Vector3(INF, INF, INF)
	var b_hi := -b_lo
	for i in bv.size():
		if absf(bv[i].y - b_armpit) < 0.02 and absf(barm[i]) < 0.5:
			b_lo = b_lo.min(bv[i])
			b_hi = b_hi.max(bv[i])
	var kx := ((b_hi.x - b_lo.x) * 0.5 + EASE) / maxf((g_hi.x - g_lo.x) * 0.5, 0.01)
	var kz := ((b_hi.z - b_lo.z) * 0.5 + EASE) / maxf((g_hi.z - g_lo.z) * 0.5, 0.01)
	# Uniform above the armpit (sleeves and shoulders keep their modelled shape); below it only the length is taken in
	# (by the collar-to-armpit ratio) so the hem lands at the modelled proportion; flat fabric there hides the squash.
	var ku := maxf(kv, maxf(kx, kz))
	var t := Vector3(0.0, b_armpit - armpit * ku, (b_lo.z + b_hi.z) * 0.5 - (g_lo.z + g_hi.z) * 0.5 * ku)
	if strap_armholes:
		# The strap-joined rim only bounds the armpit loosely and is all straps at that height. Scale the plates' band
		# (halfway down from it) to the chest a hand below the armpit, and hang the straps from the collar line.
		var gm := (armpit + bottom) * 0.5
		var bm := b_armpit - VEST_CHEST_BELOW
		g_lo = Vector3(INF, INF, INF)
		g_hi = -g_lo
		for v in sv:
			if absf(v.y - gm) < 0.05:
				g_lo = g_lo.min(v)
				g_hi = g_hi.max(v)
		b_lo = Vector3(INF, INF, INF)
		b_hi = -b_lo
		for i in bv.size():
			if absf(bv[i].y - bm) < 0.02 and absf(barm[i]) < 0.5:
				b_lo = b_lo.min(bv[i])
				b_hi = b_hi.max(bv[i])
		kx = ((b_hi.x - b_lo.x) * 0.5 + VEST_EASE) / maxf((g_hi.x - g_lo.x) * 0.5, 0.01)
		kz = ((b_hi.z - b_lo.z) * 0.5 + VEST_EASE) / maxf((g_hi.z - g_lo.z) * 0.5, 0.01)
		ku = maxf(kx, kz)
		kv = ku
		var b_collar := _bone("Neck").y + COLLAR_ABOVE_NECK
		t = Vector3(0.0, b_collar - top * ku, (b_lo.z + b_hi.z) * 0.5 - (g_lo.z + g_hi.z) * 0.5 * ku)
	var k := Vector3(ku, ku, ku)
	# A carrier's back plate would float well off the back at the width's scale (its front is bulked out by pouches);
	# the back half (behind the chest's centre) is drawn in so the back plate rests on the back.
	var back_c := (b_lo.z + b_hi.z) * 0.5
	var back_k := 1.0
	if strap_armholes:
		back_k = clampf((back_c - b_lo.z + VEST_BACK_EASE) / maxf(back_c - (g_lo.z * ku + t.z), 0.01), 0.2, 1.0)
		print("  back half drawn in to %.0f%%" % (back_k * 100.0))
	var k_low := minf(kv, ku)
	print("rigid: scale %.3f (height %.3f, chest width %.3f, depth %.3f), below armpit %.3f, hem at %.3f" % [
			ku, kv, kx, kz, k_low, b_armpit - (armpit - bottom) * k_low])
	sleeve_k = kv
	var sleeves := {}
	var turns := {}
	for side in [1, -1]:
		if sleeveless:
			continue
		var sl := _sleeve(side, half, armpit, reach)
		sleeves[side] = sl
		var chain := SeamRings.arm_chain(sk, side)
		var g_dir := (sl.pts[sl.pts.size() - 1] - sl.pts[0]).normalized()
		var s_dir := (g_dir * k).normalized()
		var b_dir := (chain[1] - chain[0]).normalized()
		# Upper-arm radius (85th percentile of the body around shoulder-to-elbow) sets how far a baggy sleeve is taken in.
		var radii := PackedFloat32Array()
		var seg: Vector3 = chain[1] - chain[0]
		for bp in bv:
			var tt := (bp - chain[0]).dot(seg) / seg.length_squared()
			if tt > 0.3 and tt < 1.0:
				var d := (bp - (chain[0] + seg * tt)).length()
				if d < 0.09:
					radii.append(d)
		radii.sort()
		var arm_r := radii[int(radii.size() * 0.85)] if radii.size() > 0 else 0.05
		var take := clampf((arm_r + SLEEVE_EASE) / (sl.root_r * ku), SLEEVE_TAKE_MIN, 1.0)
		turns[side] = [Quaternion(s_dir, b_dir), chain[0], sl.pts[0], g_dir, take]
		print("  sleeve %s turned %.1f deg about the shoulder; arm radius %.3f, sleeve taken in to %.0f%%" % [
				"Left" if side > 0 else "Right", rad_to_deg(s_dir.angle_to(b_dir)), arm_r, take * 100.0])
	var out := PackedVector3Array()
	var nrm := PackedVector3Array()
	var w_arm := PackedFloat32Array()
	var u_of := PackedFloat32Array()
	out.resize(sv.size())
	nrm.resize(sv.size())
	w_arm.resize(sv.size())
	u_of.resize(sv.size())
	for i in sv.size():
		var p := sv[i]
		var side_i := 1 if p.x >= 0.0 else -1
		var c := _closest(sleeves[side_i].pts, p) if not sleeveless else []
		var f := 0.0
		if not sleeveless:
			var tr0: Array = turns[side_i]
			# How far out along the sleeve (garment units from the shoulder seam); turn and take-in fade in over the shoulder.
			f = smoothstep(-0.12, 0.08, (p - (tr0[2] as Vector3)).dot(tr0[3] as Vector3))
			if p.y < armpit:
				f *= smoothstep(armpit - 0.08, armpit, p.y)
			var ax: Vector3 = c[1]
			p = ax + (p - ax) * lerpf(1.0, tr0[4], f * smoothstep(0.0, 0.1, c[0] / maxf(sleeves[side_i].len_s, 0.01) + 0.05))
		var q := p * k + t
		var n := sn[i]
		if back_k < 1.0 and q.z < back_c:
			q.z = back_c + (q.z - back_c) * back_k
			n = Vector3(n.x, n.y, n.z / back_k).normalized()
		var low := 1.0 - smoothstep(half, half + 0.08, absf(p.x)) if p.y < armpit and not strap_armholes else 0.0
		if low > 0.0:
			q.y = lerpf(q.y, b_armpit - (armpit - p.y) * k_low, low)
			n = Vector3(n.x, n.y * lerpf(1.0, ku / k_low, low), n.z)
		u_of[i] = -1.0
		if not sleeveless:
			var side := 1 if p.x >= 0.0 else -1
			var sl: Sleeve = sleeves[side]
			var tr: Array = turns[side]
			var rot := Quaternion.IDENTITY.slerp(tr[0] as Quaternion, f)
			q = (tr[1] as Vector3) + rot * (q - (tr[1] as Vector3))
			n = rot * n
			p = sv[i]
			var dist := (p - (c[1] as Vector3)).length()
			var w := smoothstep(-0.03, 0.05, c[0]) * (1.0 - smoothstep(1.3 * sl.root_r, 1.8 * sl.root_r, dist))
			if c[0] < 0.0 and p.y < armpit:
				w = 0.0
			w_arm[i] = w
			if w > 0.5:
				u_of[i] = clampf(c[0] / sl.len_s, 0.0, 1.0) * sl.u_end
		out[i] = q
		nrm[i] = n.normalized()
	if strap_armholes:
		_fit_vest_width(out, nrm)
	return {"pos": out, "nrm": nrm, "w_arm": w_arm, "u": u_of}


## A carrier scaled to the chest stands off the shoulders and its cummerbund off the waist. Height by height, its sides
## are drawn in (x only, so the front's pouches keep their depth) until its outer edge sits VEST_SIDE_EASE off the torso
## (arms excluded) at that height.
func _fit_vest_width(out: PackedVector3Array, nrm: PackedVector3Array) -> void:
	var y_lo := INF
	var y_hi := -INF
	for q in out:
		y_lo = minf(y_lo, q.y)
		y_hi = maxf(y_hi, q.y)
	var nb := int(ceil((y_hi - y_lo) / VEST_WIDTH_BIN)) + 1
	var hw_b := PackedFloat32Array()
	var hw_g := PackedFloat32Array()
	hw_b.resize(nb)
	hw_g.resize(nb)
	for i in bv.size():
		var b := int((bv[i].y - y_lo) / VEST_WIDTH_BIN)
		if b >= 0 and b < nb and barm[i] < 0.5:
			hw_b[b] = maxf(hw_b[b], absf(bv[i].x))
	for q in out:
		var b := int((q.y - y_lo) / VEST_WIDTH_BIN)
		hw_g[b] = maxf(hw_g[b], absf(q.x))
	# Smooth the measured widths over neighbouring heights so the draw-in eases from band to band.
	for _pass in 3:
		var sb := hw_b.duplicate()
		var sg := hw_g.duplicate()
		for b in nb:
			var b0 := maxi(b - 1, 0)
			var b1 := mini(b + 1, nb - 1)
			sb[b] = (hw_b[b0] + hw_b[b] + hw_b[b1]) / 3.0
			sg[b] = (hw_g[b0] + hw_g[b] + hw_g[b1]) / 3.0
		hw_b = sb
		hw_g = sg
	var lo := 1.0
	for b in nb:
		if hw_b[b] > 0.0 and hw_g[b] > 0.0:
			lo = minf(lo, (hw_b[b] + VEST_SIDE_EASE) / hw_g[b])
	print("  sides drawn in to as little as %.0f%% overall (front panel kept)" % (lo * 100.0))
	for i in out.size():
		var f := (out[i].y - y_lo) / VEST_WIDTH_BIN - 0.5
		var b0 := clampi(int(floor(f)), 0, nb - 1)
		var b1 := mini(b0 + 1, nb - 1)
		var w := clampf(f - floor(f), 0.0, 1.0)
		var hb := lerpf(hw_b[b0], hw_b[b1], w)
		var hg := lerpf(hw_g[b0], hw_g[b1], w)
		var target := hb + VEST_SIDE_EASE
		if hb <= 0.0 or hg <= target:
			continue
		# The middle (front panel, its magazines and pouches) keeps its modelled width; only what lies outside it (the
		# cummerbund's wrap, the straps' outer edges) is taken in, so the outer edge lands on the target.
		var keep := target * VEST_WIDTH_KEEP
		var ax := absf(out[i].x)
		if ax <= keep:
			continue
		var k := maxf((target - keep) / (hg - keep), VEST_WIDTH_MIN)
		out[i].x = signf(out[i].x) * (keep + (ax - keep) * k)
		nrm[i] = Vector3(nrm[i].x / k, nrm[i].y, nrm[i].z).normalized()

## `shell`: see the var. The shell's offset is measured back (median distance along the body normals), each vertex is
## matched to the body vertex that, pushed out by it, lands on it, and copies its weights (legs folded into the hips as
## for every top). Then the rims, which follow the body's triangle edges in a saw-tooth, are relaxed along themselves
## and put back on the offset surface.
func _fit_shell() -> Dictionary:
	var grid := _build_grid(bv, func(_i): return true)
	# The offset: the commonest distance out along the normal over the vertices standing straight over a body vertex
	# (procedural hardware riding on a helmet shell is neither, and may outnumber the dome).
	var bins := {}
	for i in sv.size():
		var nb := _nearest(grid, bv, sv[i], 1)
		if nb.is_empty():
			continue
		var j: int = nb[0][0]
		var d := (sv[i] - bv[j]).dot(bn[j])
		if (sv[i] - bv[j] - bn[j] * d).length() < 0.001:
			var key := roundi(d * 2000.0)
			bins[key] = bins.get(key, 0) + 1
	var off := 0.0
	var most := 0
	for key in bins:
		if bins[key] > most:
			most = bins[key]
			off = key / 2000.0
	# Headgear and headsets may carry hardware that is not on the body (tools/shell_extras.gd): rigid on the Head. A
	# headset is nothing but (no offset found over a real cut): all of it.
	var head_part := slots.has("headgear") or slots.has("ears")
	var all_rigid := head_part and most < 50
	var attached := 0
	var src := PackedInt32Array()
	src.resize(sv.size())
	var miss := 0
	var worst := 0.0
	for i in sv.size():
		if all_rigid:
			src[i] = -1
			attached += 1
			continue
		var best := -1
		var bd := INF
		# Far out (a helmet's offset) the source is not always among the nearest: search from below the shell too.
		for e in _nearest(grid, bv, sv[i], 8) + _nearest(grid, bv, sv[i] - sn[i] * off, 8):
			var d := sv[i].distance_to(bv[e[0]] + bn[e[0]] * off)
			if d < bd:
				bd = d
				best = e[0]
		if head_part and (bd > SHELL_SNAP or slots.has("headgear") and suv[i].x > SHELL_HARDWARE_U):
			src[i] = -1
			attached += 1
			continue
		src[i] = best
		worst = maxf(worst, bd)
		if bd > SHELL_SNAP:
			miss += 1
	print("shell: offset %.4f, worst match %.4f, %d of %d vertices off the body by more than %.3f, %d rigid on the Head" % [
			off, worst, miss, sv.size(), SHELL_SNAP, attached])
	if miss > sv.size() / 50:
		printerr("not a shell from tools/export_shell.gd (or Meshy moved it): fit it without `shell`")
		return {}
	# Where the body splits a vertex (a UV or hard-normal seam), export_shell pushed each copy along its own normal and
	# opened a slit the body shows through: weld shell vertices whose body sources coincide, at their average.
	var groups := {}
	for i in sv.size():
		if src[i] < 0:
			continue
		var key := Vector3i((bv[src[i]] * 20000.0).round())
		if not groups.has(key):
			groups[key] = []
		groups[key].append(i)
	var nrm := sn.duplicate()
	var pos := sv.duplicate()
	var slits := 0
	for key in groups:
		var g: Array = groups[key]
		var p := Vector3()
		var n := Vector3()
		for i in g:
			p += sv[i]
			n += sn[i]
		p /= g.size()
		n = n.normalized() if n.length_squared() > 1e-8 else sn[g[0]]
		for i in g:
			if pos[i].distance_to(p) > 1e-5:
				slits += 1
			weld[i] = g[0]
			src[i] = src[g[0]]
			pos[i] = p
			nrm[i] = n
	print("shell: %d vertices closed onto seam twins" % slits)
	var count := {}
	for t in sidx.size() / 3:
		for k in 3:
			var key := _ekey(sidx[t * 3 + k], sidx[t * 3 + (k + 1) % 3])
			count[key] = count.get(key, 0) + 1
	var rim := {}
	for key in count:
		if count[key] == 1:
			for pr in [[key.x, key.y], [key.y, key.x]]:
				if src[pr[0]] < 0:
					continue
				if not rim.has(pr[0]):
					rim[pr[0]] = []
				rim[pr[0]].append(pr[1])
	var moved := 0.0
	for it in SHELL_RIM_PASSES:
		var nxt := {}
		for w in rim:
			if rim[w].size() == 2:
				nxt[w] = pos[w].lerp((pos[rim[w][0]] + pos[rim[w][1]]) * 0.5, 0.5)
		for w in nxt:
			pos[w] = nxt[w]
	for w in rim:
		# Along the vertex's own source: at a helmet's offset the nearest body point may be an ear.
		var j := src[w]
		pos[w] += bn[j] * (off - (pos[w] - bv[j]).dot(bn[j]))
		moved = maxf(moved, pos[w].distance_to(sv[w]))
	# Over the trousers' waistband the shell stands out like any fitted top's hem (CLEAR and a little), or the two
	# surfaces fight.
	var band_top := _bone("Hips").y + WAIST_ABOVE_HIPS + SHELL_OVER_FADE
	for i in sv.size():
		if weld[i] == i and pos[i].y < band_top and _shell_top():
			var j := src[i]
			var f := 1.0 - smoothstep(band_top - SHELL_OVER_FADE, band_top, pos[i].y)
			pos[i] += bn[j] * maxf(CLEAR + SHELL_OVER - off, 0.0) * f
	for i in sv.size():
		pos[i] = pos[weld[i]]
	print("shell: %d rim vertices relaxed, at most %.4f" % [rim.size(), moved])
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var w_arm := PackedFloat32Array()
	var u_of := PackedFloat32Array()
	w_arm.resize(sv.size())
	u_of.resize(sv.size())
	var chains := {1: SeamRings.arm_chain(sk, 1), -1: SeamRings.arm_chain(sk, -1)}
	var fold_legs := _shell_top()
	for i in sv.size():
		var j := src[i]
		if j < 0 and not all_rigid:
			# Attached hardware (a chin strap on the jaw) moves with the skin under it, not the Head alone, or the face
			# slides out from behind it in any pose.
			var near := _nearest(grid, bv, sv[i], 1)
			if not near.is_empty():
				j = near[0][0]
		if j < 0:
			bones.append_array([head_bind, 0, 0, 0])
			weights.append_array([1.0, 0.0, 0.0, 0.0])
			u_of[i] = -1.0
			continue
		var d := {}
		for k in bper:
			var w := bw[j * bper + k]
			if w > 0.0:
				var bone := bb[j * bper + k]
				if fold_legs and hips_bind >= 0 and bone in leg_bind:
					bone = hips_bind
				d[bone] = d.get(bone, 0.0) + w
		var pairs := []
		for bone in d:
			pairs.append([bone, d[bone]])
		pairs.sort_custom(func(a, b): return a[1] > b[1])
		var tot := 0.0
		for k in mini(4, pairs.size()):
			tot += pairs[k][1]
		for k in 4:
			bones.append(pairs[k][0] if k < pairs.size() else 0)
			weights.append(pairs[k][1] / tot if k < pairs.size() else 0.0)
		w_arm[i] = absf(barm[j])
		u_of[i] = -1.0
		if absf(barm[j]) > 0.5:
			u_of[i] = _chain_u(chains[1 if barm[j] > 0.0 else -1], bv[j])
	return {"pos": pos, "nrm": nrm, "w_arm": w_arm, "u": u_of, "weights": [bones, weights], "src": src, "rim": rim, "off": off}


## A shell top (torso / sleeves) rather than trousers, a helmet or a glove: it hangs from the hips and is split later.
func _shell_top() -> bool:
	for s in slots:
		if s == "torso" or s.begins_with("sleeve"):
			return true
	return false


## Drops every triangle whose centre is on the other side of x = 0 (`side`: +1 keeps the left, +x).
func _keep_side(side: int) -> void:
	var remap := PackedInt32Array()
	remap.resize(sv.size())
	remap.fill(-1)
	var nv := PackedVector3Array()
	var nn := PackedVector3Array()
	var nuv := PackedVector2Array()
	var ni := PackedInt32Array()
	for t in sidx.size() / 3:
		var c := (sv[sidx[t * 3]] + sv[sidx[t * 3 + 1]] + sv[sidx[t * 3 + 2]]) / 3.0
		if c.x * side <= 0.0:
			continue
		for k in 3:
			var i := sidx[t * 3 + k]
			if remap[i] < 0:
				remap[i] = nv.size()
				nv.append(sv[i])
				nn.append(sn[i])
				nuv.append(suv[i])
			ni.append(remap[i])
	sv = nv
	sn = nn
	suv = nuv
	sidx = ni
	print("side %s: %d verts, %d tris" % ["L" if side > 0 else "R", sv.size(), sidx.size() / 3])


## A shell's own source triangles: every body vertex a shell vertex was cut from, except within HIDE_RIM of the
## (relaxed) rims, where the skin under the open edge must stay or the cut shows a hole.
func _shell_hide(sf: Dictionary) -> PackedInt32Array:
	var src: PackedInt32Array = sf["src"]
	var pos: PackedVector3Array = sf["pos"]
	var rim_pts := PackedVector3Array()
	for w in sf["rim"]:
		rim_pts.append(pos[w])
	var rim_grid := _build_grid(rim_pts, func(_i): return true)
	# The further the shell stands off, the further in under its open edge the skin shows (a helmet's rim).
	var margin := HIDE_RIM + 2.0 * float(sf["off"])
	var covered := PackedByteArray()
	covered.resize(bv.size())
	for i in sv.size():
		var j := src[i]
		if j < 0:
			continue
		var r := _nearest(rim_grid, rim_pts, bv[j], 1)
		if r.is_empty() or r[0][1] > margin:
			covered[j] = 1
	# Body vertices split at UV seams share a place: cover every copy.
	var at := {}
	for j in bv.size():
		if covered[j]:
			at[Vector3i((bv[j] * 20000.0).round())] = true
	for j in bv.size():
		if at.has(Vector3i((bv[j] * 20000.0).round())):
			covered[j] = 1
	var idx: PackedInt32Array = body_mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	var hide := PackedInt32Array()
	for t in idx.size() / 3:
		if covered[idx[t * 3]] and covered[idx[t * 3 + 1]] and covered[idx[t * 3 + 2]]:
			hide.append(t)
	print("shell hides %d of %d body triangles" % [hide.size(), idx.size() / 3])
	return hide


## Where p projects onto a shoulder -> elbow -> cuff chain, 0 at the shoulder joint and 1 at the cuff.
func _chain_u(c: PackedVector3Array, p: Vector3) -> float:
	var total := c[0].distance_to(c[1]) + c[1].distance_to(c[2])
	var best := INF
	var arc := 0.0
	var base := 0.0
	for s in 2:
		var a := c[s]
		var b := c[s + 1]
		var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
		var d := p.distance_to(a.lerp(b, t))
		if d < best:
			best = d
			arc = base + t * a.distance_to(b)
		base += a.distance_to(b)
	return clampf(arc / total, 0.0, 1.0)


# --- boots --------------------------------------------------------------------------------------------------------

## Room past the bare foot's heel-to-toe length and how far the sole sinks below the body's lowest point (metres).
const TOE_ROOM := 0.04
const SOLE_SINK := 0.005


## Boots: each piece (one per side of x) kept rigid, turned so its sole's long axis follows the body's foot (Foot ->
## ToeBase), scaled uniformly so it is the bare foot's length plus TOE_ROOM, and set heel-to-toe and side-to-side over
## the foot with the sole at the body's lowest point.
func _fit_boots() -> Dictionary:
	var cx := _aabb(sv).get_center().x
	var out := sv.duplicate()
	var nrm := sn.duplicate()
	var w_leg := PackedFloat32Array()
	w_leg.resize(sv.size())
	w_leg.fill(1.0)
	var u_of := PackedFloat32Array()
	u_of.resize(sv.size())
	var body_low := _aabb(bv).position.y
	for side in [1, -1]:
		var lr := "Left" if side > 0 else "Right"
		var ankle := _bone(lr + "Foot")
		var f := _bone(lr + "ToeBase") - ankle
		f.y = 0.0
		f = f.normalized()
		var fp := Vector3.UP.cross(f)
		var fa := Vector2(INF, -INF)
		var fb := Vector2(INF, -INF)
		for i in bv.size():
			if bleg[i] * side > 0.5 and bv[i].y < ankle.y + 0.02:
				var al := bv[i].dot(f)
				var pe := bv[i].dot(fp)
				fa = Vector2(minf(fa.x, al), maxf(fa.y, al))
				fb = Vector2(minf(fb.x, pe), maxf(fb.y, pe))
		var mine := PackedInt32Array()
		for i in sv.size():
			if (sv[i].x - cx) * side > 0.0:
				mine.append(i)
		var box := AABB(sv[mine[0]], Vector3.ZERO)
		for i in mine:
			box = box.expand(sv[i])
		# The sole's long axis (principal axis in xz of the lowest tenth), pointing away from the shaft.
		var sole := []
		var sole_c := Vector3.ZERO
		var top_c := Vector3.ZERO
		var n_top := 0
		for i in mine:
			if sv[i].y < box.position.y + 0.1 * box.size.y:
				sole.append(sv[i])
				sole_c += sv[i]
			elif sv[i].y > box.end.y - 0.15 * box.size.y:
				top_c += sv[i]
				n_top += 1
		sole_c /= sole.size()
		top_c /= maxi(n_top, 1)
		var sxx := 0.0
		var szz := 0.0
		var sxz := 0.0
		for p in sole:
			var d: Vector3 = p - sole_c
			sxx += d.x * d.x
			szz += d.z * d.z
			sxz += d.x * d.z
		var phi := 0.5 * atan2(2.0 * sxz, sxx - szz)
		var a := Vector3(cos(phi), 0.0, sin(phi))
		var toe := sole_c - top_c
		toe.y = 0.0
		if a.dot(toe) < 0.0:
			a = -a
		var ap := Vector3.UP.cross(a)
		var ba := Vector2(INF, -INF)
		var bp := Vector2(INF, -INF)
		for i in mine:
			ba = Vector2(minf(ba.x, sv[i].dot(a)), maxf(ba.y, sv[i].dot(a)))
			bp = Vector2(minf(bp.x, sv[i].dot(ap)), maxf(bp.y, sv[i].dot(ap)))
		var s := (fa.y - fa.x + TOE_ROOM) / (ba.y - ba.x)
		var rot := Basis(Vector3.UP, a.signed_angle_to(f, Vector3.UP))
		var b0 := a * (ba.x + ba.y) * 0.5 + ap * (bp.x + bp.y) * 0.5
		b0.y = box.position.y
		var f0 := f * (fa.x + fa.y) * 0.5 + fp * (fb.x + fb.y) * 0.5
		f0.y = body_low - SOLE_SINK
		for i in mine:
			out[i] = rot * ((sv[i] - b0) * s) + f0
			nrm[i] = (rot * sn[i]).normalized()
		print("boot %s: %d verts, scale %.4f, turned %.1f deg; foot %.3f long %.3f wide, boot %.3f long %.3f wide %.3f tall" % [
			lr, mine.size(), s, rad_to_deg(a.signed_angle_to(f, Vector3.UP)), fa.y - fa.x, fb.y - fb.x,
			(ba.y - ba.x) * s, (bp.y - bp.x) * s, box.size.y * s])
	return {"pos": out, "nrm": nrm, "w_arm": w_leg, "u": u_of}


## Bins of the shaft profile around the shin (knee -> ankle) axis: height step (m) and angle count.
const TUCK_H := 0.01
const TUCK_ANG := 24
## How far the tucked trousers sit inside the shaft.
const TUCK_INSET := 0.008
## Bloused trousers: the hem covers BLOUSE_DOWN of the shaft's top and rolls under into it over BLOUSE_ROLL; the cloth
## puffs up to BLOUSE_PUFF past the leather, gathered into BLOUSE_PLEATS folds (+-BLOUSE_PLEAT of the puff), up to
## BLOUSE_UP above the rim, then eases back to the fitted leg over BLOUSE_BLEND.
const BLOUSE_DOWN := 0.035
const BLOUSE_ROLL := 0.012
const BLOUSE_UP := 0.07
const BLOUSE_BLEND := 0.05
const BLOUSE_PUFF := 0.018
const BLOUSE_PLEATS := 7.0
const BLOUSE_PLEAT := 0.45
## Body hidden under the boots up to this far above the shaft top (the rim's thickness covers the edge) and, with the
## trousers bloused over them, up to BLOUSE_UP + TUCK_HIDE_EXTRA above it.
const BOOT_HIDE_ABOVE := 0.005
const TUCK_HIDE_EXTRA := 0.03


## Each boot's shaft around its shin (knee -> ankle) axis: {side, cx, ank, d (up the shin), e1, e2, top (shaft top
## height per angle bin), prof (smoothed inner radius per (height, angle) bin)}.
func _shafts(bp: PackedVector3Array) -> Array:
	var cx := _aabb(bp).get_center().x
	var res := []
	for side in [1, -1]:
		var lr := "Left" if side > 0 else "Right"
		var ank := _bone(lr + "Foot")
		var d := (_bone(lr + "Leg") - ank).normalized()
		var e1 := (Vector3.RIGHT - d * d.x).normalized()
		var sh := {"side": side, "cx": cx, "ank": ank, "d": d, "e1": e1, "e2": d.cross(e1)}
		var inner := {}
		var outer := {}
		var top := PackedFloat32Array()
		top.resize(TUCK_ANG)
		top.fill(-INF)
		for p in bp:
			if (p.x - cx) * side <= 0.0:
				continue
			var c := _polar(sh, p)
			if c.y > 0.2:
				continue
			var k := Vector2i(floori(c.x / TUCK_H), int(c.z))
			inner[k] = minf(inner.get(k, INF), c.y)
			outer[k] = maxf(outer.get(k, 0.0), c.y)
			top[int(c.z)] = maxf(top[int(c.z)], c.x)
		# Smooth the profile (the shell is noisy: laces, folds) and fill holes from neighbours.
		var prof := {}
		var oprof := {}
		for k in inner:
			var s := 0.0
			var so := 0.0
			var n := 0
			for dh in range(-2, 3):
				for da in range(-1, 2):
					var kk := Vector2i(k.x + dh, posmod(k.y + da, TUCK_ANG))
					if inner.has(kk):
						s += inner[kk]
						so = maxf(so, outer[kk])
						n += 1
			prof[k] = s / n
			oprof[k] = so
		sh["top"] = top
		sh["prof"] = prof
		sh["oprof"] = oprof
		res.append(sh)
	return res


## (height along the shin, radius, angle bin) of p about a shaft's axis.
func _polar(sh: Dictionary, p: Vector3) -> Vector3:
	var q: Vector3 = p - sh["ank"]
	var r := Vector2(q.dot(sh["e1"]), q.dot(sh["e2"]))
	return Vector3(q.dot(sh["d"]), r.length(), posmod(int(floor((r.angle() + PI) / TAU * TUCK_ANG)), TUCK_ANG))


func _shaft_radius(sh: Dictionary, h: float, a: int, key := "prof") -> float:
	var prof: Dictionary = sh[key]
	var hb := floori(h / TUCK_H)
	for reach in 4:
		for dh in [0, -reach, reach]:
			for da in [0, -reach, reach]:
				var kk := Vector2i(hb + dh, posmod(a + da, TUCK_ANG))
				if prof.has(kk):
					return prof[kk]
	return INF


## Body triangles (on a boot's side) whose vertices all lie below its shaft top plus `above`. The boots are closed from
## the sole up, so nothing under them is ever seen; hiding all of it (not only what lies close under the leather) stops
## the bare foot and ankle poking through the rigid shell in any pose.
func _under_boots(shafts: Array, above: float) -> PackedInt32Array:
	var under := PackedByteArray()
	under.resize(bv.size())
	for i in bv.size():
		for sh in shafts:
			if bleg[i] * sh["side"] < 0.5:
				continue
			var c := _polar(sh, bv[i])
			if c.y < 0.25 and c.x < (sh["top"] as PackedFloat32Array)[int(c.z)] + above:
				under[i] = 1
	var body := (load(BODY) as PackedScene).instantiate()
	var mi: MeshInstance3D = body.find_children("*", "MeshInstance3D", true, false)[0]
	var idx: PackedInt32Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	body.free()
	var out := PackedInt32Array()
	for t in idx.size() / 3:
		if under[idx[t * 3]] and under[idx[t * 3 + 1]] and under[idx[t * 3 + 2]]:
			out.append(t)
	return out


## The fitted trousers bloused over the (rigid) boots: below a hem just under each shaft top the legs are pulled inside
## the leather, the hem rolls under, and above it the cloth puffs out over the rim in gathered folds before easing back
## to the fitted leg. Returned per catalogued legs part as replacement vertex positions ({part id:
## PackedVector3Array}, empty when none are fitted); OutfitAssembler swaps them in only when both are worn, so the boots
## themselves keep their modelled shape.
func _tuck(fit: Dictionary) -> Dictionary:
	var all := {}
	PartCatalog.reload()
	for p in PartCatalog.for_slot(&"legs"):
		all[String(p.id)] = _tuck_one(fit, p)
	if all.is_empty():
		print("no legs parts fitted: nothing to tuck")
	return all


func _tuck_one(fit: Dictionary, part: SoldierPart) -> PackedVector3Array:
	if not part.tags.has("bloused"):
		return _over_one(fit, part)
	var pv: PackedVector3Array = part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var out := pv.duplicate()
	var moved := 0
	for sh in fit["shafts"]:
		var top: PackedFloat32Array = sh["top"]
		var orim := PackedFloat32Array()    # shaft's outer radius at its top, per angle
		orim.resize(TUCK_ANG)
		for a in TUCK_ANG:
			orim[a] = _shaft_radius(sh, top[a] - TUCK_H, a, "oprof")
		var ank: Vector3 = sh["ank"]
		var d: Vector3 = sh["d"]
		for i in pv.size():
			if (pv[i].x - sh["cx"]) * sh["side"] <= 0.0:
				continue
			var c := _polar(sh, pv[i])
			if c.y > 0.2 or c.y <= 0.0:
				continue
			var a := int(c.z)
			var hem := top[a] - BLOUSE_DOWN
			var r := c.y
			if c.x < hem - BLOUSE_ROLL:
				# Inside the shaft: never seen, kept clear of the leather.
				r = minf(c.y, _shaft_radius(sh, c.x, a) - TUCK_INSET)
			elif c.x < hem:
				# The hem rolls under the blouse into the shaft.
				var o := _shaft_radius(sh, c.x, a, "oprof") + OVER_EASE
				var f := (c.x - (hem - BLOUSE_ROLL)) / BLOUSE_ROLL
				r = lerpf(_shaft_radius(sh, c.x, a) - TUCK_INSET, o, f)
			elif c.x < top[a] + BLOUSE_UP + BLOUSE_BLEND:
				var o: float = (_shaft_radius(sh, c.x, a, "oprof") if c.x < top[a] - TUCK_H else orim[a]) + OVER_EASE
				var t := clampf((c.x - hem) / (BLOUSE_DOWN + BLOUSE_UP), 0.0, 1.0)
				var q := pv[i] - ank
				var th := atan2(q.dot(sh["e2"]), q.dot(sh["e1"]))
				var bulge := BLOUSE_PUFF * sin(PI * pow(t, 0.6)) * (1.0 + BLOUSE_PLEAT * sin(th * BLOUSE_PLEATS))
				r = maxf(c.y, o) + bulge
				if c.x > top[a] + BLOUSE_UP:
					r = lerpf(r, c.y, smoothstep(0.0, 1.0, (c.x - top[a] - BLOUSE_UP) / BLOUSE_BLEND))
			if is_finite(r) and r > 0.0 and absf(r - c.y) > 1e-5:
				var axial := ank + d * (pv[i] - ank).dot(d)
				out[i] = axial + (pv[i] - axial) * (r / c.y)
				moved += 1
	print("bloused %d of %d %s vertices over the boots" % [moved, pv.size(), part.id])
	return out


## Trousers worn over the boots (every legs part not tagged "bloused") hang straight: beside the shaft each leg is a tube
## OVER_EASE past the collar's outer radius (per angle), draped over the boot wherever it swells past that (the instep),
## fading back to the fitted leg over OVER_BLEND above the top. The leg below that is remapped (not clamped, so the
## cloth keeps its spacing) down to a hem OVER_HEM along the shin from the ankle joint: the bottom of the laces.
const OVER_EASE := 0.008
const OVER_BLEND := 0.08
## The tube follows the shaft's collar: its widest over this band below the top.
const OVER_COLLAR := 0.04
const OVER_HEM := -0.01
## The drape over the instep never rises more than this past the tube; the toe box below stays covered by the boot.
const OVER_INSTEP := 0.025
## Height bins for the leg's envelope, and the deepest fold kept below it.
const OVER_ENV_H := 0.02
const OVER_FOLD := 0.02


func _over_one(fit: Dictionary, part: SoldierPart) -> PackedVector3Array:
	var pv: PackedVector3Array = part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var out := pv.duplicate()
	var moved := 0
	for sh in fit["shafts"]:
		var top: PackedFloat32Array = sh["top"]
		var ank: Vector3 = sh["ank"]
		var d: Vector3 = sh["d"]
		# Tube radius per angle: the collar's widest, plus ease.
		var tube := PackedFloat32Array()
		tube.resize(TUCK_ANG)
		for a in TUCK_ANG:
			var r := 0.0
			var h := top[a] - OVER_COLLAR
			while h < top[a]:
				var o := _shaft_radius(sh, h, a, "oprof")
				if o < INF:
					r = maxf(r, o)
				h += TUCK_H
			tube[a] = r + OVER_EASE
		# The leg's lowest point per angle: the stretch below the blend is lifted by remapping it onto [hem, blend], so
		# the cloth keeps its spacing (and its texture) instead of piling up at the hem.
		var lo := PackedFloat32Array()
		lo.resize(TUCK_ANG)
		lo.fill(INF)
		# The leg's outer envelope per (angle, height bin): each vertex is pushed out by the tube's gap to it, so the
		# folds keep their depth instead of all landing on one cylinder (which stacks them into streaks).
		var env := {}
		for i in pv.size():
			if (pv[i].x - sh["cx"]) * sh["side"] <= 0.0:
				continue
			var c := _polar(sh, pv[i])
			if c.y > 0.0 and c.y <= 0.2 and c.x <= top[int(c.z)] + OVER_BLEND:
				lo[int(c.z)] = minf(lo[int(c.z)], c.x)
				var key := Vector2i(int(c.z), floori(c.x / OVER_ENV_H))
				env[key] = maxf(env.get(key, 0.0), c.y)
		for i in pv.size():
			if (pv[i].x - sh["cx"]) * sh["side"] <= 0.0:
				continue
			var c := _polar(sh, pv[i])
			var a := int(c.z)
			if c.y > 0.2 or c.y <= 0.0 or c.x > top[a] + OVER_BLEND:
				continue
			# Everything is sampled smoothly between the angle bins (and the envelope between height bins too): stepping
			# from bin to bin tears the cloth into horizontal streaks.
			var q: Vector3 = pv[i] - ank
			var af := (Vector2(q.dot(sh["e1"]), q.dot(sh["e2"])).angle() + PI) / TAU * TUCK_ANG - 0.5
			var a0 := posmod(floori(af), TUCK_ANG)
			var a1 := (a0 + 1) % TUCK_ANG
			var wa := af - floorf(af)
			var t_top := lerpf(top[a0], top[a1], wa)
			var low := lerpf(minf(lo[a0], 1.0), minf(lo[a1], 1.0), wa)
			var hf := c.x / OVER_ENV_H - 0.5
			var h0 := floori(hf)
			var wh := hf - h0
			var e := 0.0
			for k in 4:
				var kk := Vector2i(a0 if k < 2 else a1, h0 + (k & 1))
				e += float(env.get(kk, c.y)) * (wa if k >= 2 else 1.0 - wa) * (wh if k & 1 else 1.0 - wh)
			var tb := t_top + OVER_BLEND
			var h := c.x
			if c.x < tb:
				h = OVER_HEM + (c.x - low) * (tb - OVER_HEM) / maxf(tb - low, 0.001)
			# Hang at the collar's tube, draped over the boot where it swells past that (the instep under the laces).
			var o0 := _shaft_radius(sh, h, a0, "oprof")
			var o1 := _shaft_radius(sh, h, a1, "oprof")
			var tr := lerpf(tube[a0], tube[a1], wa)
			var drape := minf(lerpf(o0 if o0 < INF else 0.0, o1 if o1 < INF else 0.0, wa) + OVER_EASE, tr + OVER_INSTEP)
			var r := maxf(tr, drape) + maxf(c.y - e, -OVER_FOLD)
			if c.x > t_top:
				r = lerpf(r, c.y, smoothstep(0.0, 1.0, (c.x - t_top) / OVER_BLEND))
			var axial := ank + d * (pv[i] - ank).dot(d)
			var radial := (pv[i] - axial) / c.y
			out[i] = ank + d * h + radial * maxf(r, c.y)
			moved += 1
	print("hung %d of %d %s vertices straight over the boots" % [moved, pv.size(), part.id])
	return out


# --- trousers -----------------------------------------------------------------------------------------------------

## Waistband top above the hips joint; cuff below the ankle joint (over the top of the foot; boots cover it).
const WAIST_ABOVE_HIPS := 0.10
const CUFF_PAST_ANKLE := 0.03
## Snug at the waist (a top's hem hangs over it), loose round the legs.
const WAIST_EASE := 0.006
const LEG_EASE := 0.018
const BOTTOM_CLEAR := 0.005
## Top of the waistband kept within the radius of the cloth just below it (see _tame_hem).
const WAIST_BAND := 0.035
const WAIST_SNUG := 0.009


## Trousers: the waist and seat by slices (one vertical scale from the crotch up to the waistband, width and depth to
## the body's), each leg as a tube mapped along hip -> knee -> ankle like a sleeve, blended just below the crotch.
func _fit_bottom() -> Dictionary:
	var box := _aabb(sv)
	var top := box.end.y
	var bottom := box.position.y
	var h := box.size.y
	var nb := 200
	var minx := PackedFloat32Array()
	minx.resize(nb)
	minx.fill(INF)
	for v in sv:
		var k := clampi(int((v.y - bottom) / h * nb), 0, nb - 1)
		minx[k] = minf(minx[k], absf(v.x - box.get_center().x))
	var crotch := top
	for k in nb:
		if minx[k] < 0.01 * box.size.x:
			crotch = bottom + (k + 0.5) * h / nb
			break
	var hips := _bone("Hips")
	var knee_y := _bone("LeftLeg").y
	var b_crotch := INF
	for i in bv.size():
		if absf(bv[i].x - hips.x) < 0.012 and bv[i].y > knee_y:
			b_crotch = minf(b_crotch, bv[i].y)
	var b_waist := hips.y + WAIST_ABOVE_HIPS
	var kv := (b_waist - b_crotch) / (top - crotch)
	print("trousers top %.3f crotch %.3f bottom %.3f -> body crotch %.3f waist %.3f, seat vertical scale %.3f" % [
			top, crotch, bottom, b_crotch, b_waist, kv])

	var legs := {}
	for side in [1, -1]:
		legs[side] = _trouser_leg(side, crotch, bottom, h, b_crotch - 0.01 * h * kv, box.get_center().x)
	var w_leg := PackedFloat32Array()
	var u_of := PackedFloat32Array()
	w_leg.resize(sv.size())
	u_of.resize(sv.size())
	var proj := []
	proj.resize(sv.size())
	for i in sv.size():
		var p := sv[i]
		var sl: Sleeve = legs[1 if p.x >= box.get_center().x else -1]
		var c := _closest(sl.pts, p)
		proj[i] = c
		var w := 0.0 if p.y > crotch else smoothstep(0.0, 0.06 * sl.len_s, c[0])
		w_leg[i] = w
		u_of[i] = clampf(c[0] / sl.len_s, 0.0, 1.0) if w > 0.5 else -1.0

	var g := _slices(sv, func(i): return w_leg[i] < 0.5, bottom, top, YBIN)
	var b := _slices(bv, func(i): return absf(barm[i]) < 0.5, b_crotch - 0.2, b_waist + 0.05, YBIN)
	for side in [1, -1]:
		_arm_ratio(legs[side], w_leg, side, bleg, LEG_EASE)
	var out := PackedVector3Array()
	var nrm := PackedVector3Array()
	out.resize(sv.size())
	nrm.resize(sv.size())
	for i in sv.size():
		var p := sv[i]
		var n := sn[i]
		var tp := p
		var tn := n
		if w_leg[i] < 1.0:
			var y := b_crotch + (p.y - crotch) * kv
			var gs: Vector4 = _slice_at(g, p.y)
			var bs: Vector4 = _slice_at(b, y)
			var kx := (bs.x + WAIST_EASE) / maxf(gs.x, 0.01)
			var kz := ((bs.w - bs.z) * 0.5 + WAIST_EASE) / maxf((gs.w - gs.z) * 0.5, 0.01)
			var gz := (gs.z + gs.w) * 0.5
			var bz := (bs.z + bs.w) * 0.5
			tp = Vector3(hips.x + (p.x - box.get_center().x) * kx, y, bz + (p.z - gz) * kz)
			tn = Vector3(n.x / kx, n.y / kv, n.z / kz).normalized()
		var ap := tp
		var an := tn
		if w_leg[i] > 0.0:
			var sl: Sleeve = legs[1 if p.x >= box.get_center().x else -1]
			var c: Array = proj[i]
			var u: float = c[0] / sl.len_s
			var ts: Vector3 = c[2]
			var off: Vector3 = p - (c[1] as Vector3)
			off -= ts * off.dot(ts)
			var at := _along(sl.body, u * sl.len_b)
			var tb: Vector3 = at[1]
			var r := Quaternion(ts, tb)
			var kr := sl.ratio[clampi(int(u * UBINS), 0, UBINS - 1)]
			ap = (at[0] as Vector3) + r * (off * kr)
			var npar := ts * n.dot(ts)
			var kl := sl.len_b / sl.len_s
			an = (r * (npar / kl + (n - npar) / kr)).normalized()
		out[i] = tp.lerp(ap, w_leg[i])
		nrm[i] = tn.lerp(an, w_leg[i]).normalized()
	return {"pos": out, "nrm": nrm, "w_arm": w_leg, "u": u_of}


## A trouser leg's centre line (bounding-box middles of thin horizontal slices from the crotch down, extended to the
## cuff) and the body leg it maps to: from the thigh at the crotch, through the knee, past the ankle.
func _trouser_leg(side: int, crotch: float, bottom: float, h: float, b_start_y: float, cx: float) -> Sleeve:
	var sl := Sleeve.new()
	var mids := PackedVector3Array()
	var y := crotch - 0.01 * h
	while y > bottom + 0.006 * h:
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		var n := 0
		for v in sv:
			if (v.x - cx) * side > 0.0 and absf(v.y - y) < 0.004 * h:
				lo = lo.min(v)
				hi = hi.max(v)
				n += 1
		if n > 6:
			mids.append(Vector3((lo.x + hi.x) * 0.5, y, (lo.z + hi.z) * 0.5))
		y -= 0.02 * h
	var smooth := mids.duplicate()
	for k in range(1, mids.size() - 1):
		smooth[k] = (mids[k - 1] + mids[k] * 2.0 + mids[k + 1]) * 0.25
	var end := smooth[smooth.size() - 1]
	var tail := (end - smooth[smooth.size() - 2]).normalized()
	end += tail * ((end.y - bottom) / maxf(absf(tail.y), 0.3))
	sl.pts.append_array(smooth)
	sl.pts.append(end)
	sl.len_s = _length(sl.pts)
	var pre := "Left" if side > 0 else "Right"
	var hip := _bone(pre + "UpLeg")
	var knee := _bone(pre + "Leg")
	var ankle := _bone(pre + "Foot")
	var start := hip.lerp(knee, (hip.y - b_start_y) / (hip.y - knee.y))
	sl.body = PackedVector3Array([start, knee, ankle + (ankle - knee).normalized() * CUFF_PAST_ANKLE])
	sl.len_b = _length(sl.body)
	print("leg %s: garment %.3f long (splay %.1f deg) -> leg %.3f m, length scale %.2f" % [
			pre, sl.len_s, rad_to_deg(atan2(absf(end.x - smooth[0].x), smooth[0].y - end.y)), sl.len_b, sl.len_b / sl.len_s])
	return sl


## The sleeve's centre line from bounding-box middles of thin slices across it, extended in to the shoulder joint's
## place (the torso's edge), and the body arm it maps to.
func _sleeve(side: int, half: float, armpit: float, reach: float) -> Sleeve:
	var sl := Sleeve.new()
	var mids := PackedVector3Array()
	var x := half + 0.04
	while x < reach - 0.01:
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		var n := 0
		for v in sv:
			if absf(v.x * side - x) < 0.006 and v.y > armpit - 0.1:
				lo = lo.min(v)
				hi = hi.max(v)
				n += 1
		if n > 6:
			mids.append(Vector3(x * side, (lo.y + hi.y) * 0.5, (lo.z + hi.z) * 0.5))
		x += 0.02
	# Smooth the centre line (the slices are noisy round the folds).
	var smooth := mids.duplicate()
	for k in range(1, mids.size() - 1):
		smooth[k] = (mids[k - 1] + mids[k] * 2.0 + mids[k + 1]) * 0.25
	var first := smooth[0]
	var dir := (smooth[mini(3, smooth.size() - 1)] - first).normalized()
	var joint := first - dir * ((first.x * side - half) / maxf(absf(dir.x), 0.3))
	var end := smooth[smooth.size() - 1]
	var tail := (end - smooth[smooth.size() - 2]).normalized()
	end += tail * ((reach - end.x * side) / maxf(absf(tail.x), 0.3))
	sl.pts.append(joint)
	sl.pts.append_array(smooth)
	sl.pts.append(end)
	sl.len_s = _length(sl.pts)
	var pre := "Left" if side > 0 else "Right"
	var chain := SeamRings.arm_chain(sk, side)
	sl.body = chain
	if cuff != "":
		# A short sleeve: the body chain stops at the cuff's ring; sleeve_u stays in whole-arm units (u_end).
		var arc := 0.0
		if cuff == "auto":
			# The sleeve keeps the torso's scale (a fixed ring crushes a long garment sleeve into accordion folds),
			# its cuff between mid-bicep and just above the elbow.
			arc = clampf(sl.len_s * sleeve_k, SeamRings.arm_arc(sk, side, "mid_bicep"),
					SeamRings.arm_arc(sk, side, "above_elbow"))
		else:
			arc = SeamRings.arm_arc(sk, side, cuff)
		var at := _along(chain, arc)
		sl.body = PackedVector3Array([chain[0]])
		if arc > chain[0].distance_to(chain[1]) + 0.001:
			sl.body.append(chain[1])
		sl.body.append(at[0])
		sl.u_end = arc / _length(chain)
	sl.len_b = _length(sl.body)
	for v in sv:
		if absf(v.x * side - half - 0.04) < 0.01 and v.y > armpit - 0.02:
			sl.root_r = maxf(sl.root_r, (v - smooth[0]).length())
	print("sleeve %s: garment %.3f long (droop %.1f deg, forward %.1f deg) -> arm %.3f m, length scale %.2f, root radius %.3f" % [
			pre, sl.len_s, rad_to_deg(atan2(first.y - end.y, absf(end.x - first.x))),
			rad_to_deg(atan2(end.z - first.z, absf(end.x - first.x))), sl.len_b, sl.len_b / sl.len_s, sl.root_r])
	return sl


## Per u bin: (the body limb's mean radius + ease) / the sleeve's (or trouser leg's) mean radius, smoothed. `lim` is the
## body's signed arm or leg weight.
func _arm_ratio(sl: Sleeve, w_arm: PackedFloat32Array, side: int, lim: PackedFloat32Array, ease: float) -> void:
	var gs := PackedFloat32Array()
	var gn := PackedFloat32Array()
	var bs := PackedFloat32Array()
	var bnn := PackedFloat32Array()
	for a in [gs, gn, bs, bnn]:
		a.resize(UBINS)
	for i in sv.size():
		if w_arm[i] < 0.9 or sv[i].x * side < 0.0:
			continue
		var c := _closest(sl.pts, sv[i])
		var k := clampi(int(c[0] / sl.len_s * UBINS), 0, UBINS - 1)
		gs[k] += (sv[i] - (c[1] as Vector3)).length()
		gn[k] += 1
	for i in bv.size():
		if lim[i] * side < 0.5:
			continue
		var c := _closest(sl.body, bv[i])
		if c[0] < 0.0 or c[0] > sl.len_b:
			continue
		var k := clampi(int(c[0] / sl.len_b * UBINS), 0, UBINS - 1)
		bs[k] += (bv[i] - (c[1] as Vector3)).length()
		bnn[k] += 1
	var raw := PackedFloat32Array()
	raw.resize(UBINS)
	var last := 0.55
	for k in UBINS:
		if gn[k] > 0 and bnn[k] > 0:
			last = (bs[k] / bnn[k] + ease) / (gs[k] / gn[k])
		raw[k] = last
	sl.ratio.resize(UBINS)
	for k in UBINS:
		sl.ratio[k] = (raw[maxi(k - 1, 0)] + raw[k] * 2.0 + raw[mini(k + 1, UBINS - 1)]) * 0.25
	print("  radial scale by u: ", Array(sl.ratio).map(func(r): return snappedf(r, 0.01)))


func _length(p: PackedVector3Array) -> float:
	var l := 0.0
	for k in p.size() - 1:
		l += p[k].distance_to(p[k + 1])
	return l


## [arc length (negative before the first point, past the end beyond the last), closest point, tangent].
func _closest(p: PackedVector3Array, q: Vector3) -> Array:
	var best := INF
	var res := []
	var acc := 0.0
	for k in p.size() - 1:
		var a := p[k]
		var seg := p[k + 1] - a
		var l := seg.length()
		var d := seg / l
		var t := (q - a).dot(d)
		if k > 0:
			t = maxf(t, 0.0)
		if k < p.size() - 2:
			t = minf(t, l)
		var c := a + d * t
		var e := q.distance_squared_to(c)
		if e < best:
			best = e
			res = [acc + t, c, d]
		acc += l
	return res


## [point, tangent] at arc length s along a polyline (extrapolated past both ends).
func _along(p: PackedVector3Array, s: float) -> Array:
	var acc := 0.0
	for k in p.size() - 1:
		var seg := p[k + 1] - p[k]
		var l := seg.length()
		if s <= acc + l or k == p.size() - 2:
			var d := seg / l
			return [p[k] + d * (s - acc), d]
		acc += l
	return [p[0], Vector3.RIGHT]


## Per y bin: Vector4(half width, unused, z min, z max), gaps filled from neighbours and smoothed.
func _slices(p: PackedVector3Array, take: Callable, y0: float, y1: float, step: float) -> Dictionary:
	var n := int(ceil((y1 - y0) / step)) + 1
	var raw := []
	raw.resize(n)
	for i in p.size():
		if not take.call(i):
			continue
		var k := int((p[i].y - y0) / step)
		if k < 0 or k >= n:
			continue
		var s = raw[k]
		if s == null:
			raw[k] = Vector4(absf(p[i].x), 0, p[i].z, p[i].z)
		else:
			raw[k] = Vector4(maxf(s.x, absf(p[i].x)), 0, minf(s.z, p[i].z), maxf(s.w, p[i].z))
	var last = null
	for k in n:
		if raw[k] == null:
			raw[k] = last
		else:
			last = raw[k]
	last = null
	for k in range(n - 1, -1, -1):
		if raw[k] == null:
			raw[k] = last
		else:
			last = raw[k]
	var sm := []
	sm.resize(n)
	for k in n:
		var acc := Vector4.ZERO
		var c := 0
		for d in range(-2, 3):
			var q := clampi(k + d, 0, n - 1)
			acc += raw[q] as Vector4
			c += 1
		sm[k] = acc / c
	return {"y0": y0, "step": step, "s": sm}


func _slice_at(sl: Dictionary, y: float) -> Vector4:
	var s: Array = sl["s"]
	var f := clampf((y - sl["y0"]) / sl["step"], 0.0, s.size() - 1.001)
	var k := int(f)
	return (s[k] as Vector4).lerp(s[mini(k + 1, s.size() - 1)], f - k)


# --- body queries -------------------------------------------------------------------------------------------------

const CELL := 0.04
var _grid := {}


func _cell(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x / CELL), floori(p.y / CELL), floori(p.z / CELL))


func _build_grid(p: PackedVector3Array, take: Callable) -> Dictionary:
	var g := {}
	for i in p.size():
		if not take.call(i):
			continue
		var c := _cell(p[i])
		if not g.has(c):
			g[c] = PackedInt32Array()
		g[c].append(i)
	return g


## The k nearest points of the grid within 2 cells, as [index, distance] sorted nearest first.
func _nearest(g: Dictionary, p: PackedVector3Array, q: Vector3, k: int, reach := 2) -> Array:
	var c := _cell(q)
	var found := []
	for x in range(-reach, reach + 1):
		for y in range(-reach, reach + 1):
			for z in range(-reach, reach + 1):
				var cell = g.get(c + Vector3i(x, y, z))
				if cell == null:
					continue
				for i in cell:
					found.append([i, q.distance_to(p[i])])
	found.sort_custom(func(a, b): return a[1] < b[1])
	return found.slice(0, k)


# --- push out, weights, hidden body -------------------------------------------------------------------------------

const HEM_BAND := 0.07
const HEM_BINS := 48

## The bottom HEM_BAND of the torso hangs straight down: no point may stand further from the torso axis (per angle) than
## the cloth just above the band. Meshy's loose hems flare out, and over the crotch, where the body narrows into the legs,
## that flare otherwise juts forward as a flat lip.
## With `waist` set, the same for the top `band` of a pair of trousers, against the cloth just below it: the waistband's
## pocket openings and belt-loop lips otherwise stand out from the hips as thin flaps.
func _tame_hem(fit: Dictionary, waist := false, band := HEM_BAND) -> void:
	var pos: PackedVector3Array = fit["pos"]
	var w_arm: PackedFloat32Array = fit["w_arm"]
	var edge := -INF if waist else INF
	for i in pos.size():
		if w_arm[i] < 0.5:
			edge = maxf(edge, pos[i].y) if waist else minf(edge, pos[i].y)
	var top := edge - band if waist else edge + band    # the band's inner boundary
	var r0 := top - 0.05 if waist else top
	var r1 := top if waist else top + 0.05
	var c := Vector2.ZERO
	var n := 0
	for i in pos.size():
		if w_arm[i] < 0.5 and pos[i].y > r0 and pos[i].y < r1:
			c += Vector2(pos[i].x, pos[i].z)
			n += 1
	c /= maxf(n, 1)
	var ref := PackedFloat32Array()
	ref.resize(HEM_BINS)
	for i in pos.size():
		if w_arm[i] < 0.5 and pos[i].y > r0 and pos[i].y < r1:
			var d := Vector2(pos[i].x, pos[i].z) - c
			var b := _hem_bin(d)
			ref[b] = maxf(ref[b], d.length())
	for b in HEM_BINS:    # fill any empty bin from its neighbours
		if ref[b] == 0.0:
			ref[b] = maxf(ref[(b + 1) % HEM_BINS], ref[(b - 1 + HEM_BINS) % HEM_BINS])
	var tamed := 0
	for i in pos.size():
		if w_arm[i] >= 0.5 or (pos[i].y < top if waist else pos[i].y > top):
			continue
		var d := Vector2(pos[i].x, pos[i].z) - c
		var lim := ref[_hem_bin(d)] * 1.02
		if lim > 0.0 and d.length() > lim:
			d = d.normalized() * lim
			pos[i] = Vector3(c.x + d.x, pos[i].y, c.y + d.y)
			tamed += 1
	fit["pos"] = pos
	print("%s: %d vertices pulled in to the band %s" % ["waist" if waist else "hem", tamed, "below" if waist else "above"])


func _hem_bin(d: Vector2) -> int:
	return clampi(int((d.angle() + PI) / TAU * HEM_BINS), 0, HEM_BINS - 1)


func _adjacency() -> Array:
	var adj := []
	adj.resize(sv.size())
	for i in sv.size():
		adj[i] = {}
	for t in sidx.size() / 3:
		for k in 3:
			var a := sidx[t * 3 + k]
			var b := sidx[t * 3 + (k + 1) % 3]
			adj[a][b] = true
			adj[b][a] = true
	for i in sv.size():
		if weld[i] != i:
			adj[i][weld[i]] = true
			adj[weld[i]][i] = true
	return adj.map(func(d): return PackedInt32Array(d.keys()))


## Trousers: the top of the waistband hugs the body (no further out than WAIST_SNUG), fading out below the band, so a
## top's hem (at CLEAR and more) always lies over it rather than being poked through by the band's uneven edge.
func _snug_waist(fit: Dictionary) -> void:
	var pos: PackedVector3Array = fit["pos"]
	var w_arm: PackedFloat32Array = fit["w_arm"]
	var top := -INF
	for i in pos.size():
		if w_arm[i] < 0.5:
			top = maxf(top, pos[i].y)
	var lo := top - WAIST_BAND - 0.02
	var grid := _build_grid(bv, func(_i): return true)
	var n := 0
	for i in pos.size():
		if pos[i].y < lo or w_arm[i] >= 0.5:
			continue
		var nb := _nearest(grid, bv, pos[i], 1, 2)
		if nb.is_empty():
			continue
		var b: int = nb[0][0]
		var d := (pos[i] - bv[b]).dot(bn[b])
		if d > WAIST_SNUG:
			pos[i] -= bn[b] * (d - WAIST_SNUG) * smoothstep(lo, top - WAIST_BAND, pos[i].y)
			n += 1
	for i in pos.size():
		pos[i] = pos[weld[i]]
	fit["pos"] = pos
	print("waist: %d vertices snugged to the body" % n)


## Anything closer to the body than CLEAR (along the nearest body vertex's normal) is pushed out; the push is spread over
## the neighbours so the cloth bulges smoothly instead of kinking.
func _push_out(fit: Dictionary) -> void:
	var pos: PackedVector3Array = fit["pos"]
	var clear := BOTTOM_CLEAR if bottom_wear else (VEST_CLEAR if strap_armholes else CLEAR)
	var ov := bv.duplicate()
	var on := bn.duplicate()
	var oc := PackedFloat32Array()
	oc.resize(bv.size())
	oc.fill(clear)
	var grid := _build_grid(ov, func(_i): return true)
	var adj := _adjacency()
	fit["adj"] = adj
	if boots:
		# Rigid leather: the boots keep their modelled shape (the foot under them is hidden) and the trousers tuck in.
		fit["shafts"] = _shafts(pos)
		fit["tuck"] = _tuck(fit)
		return
	for it in 6:
		var push := PackedVector3Array()
		push.resize(pos.size())
		var moved := 0
		for i in pos.size():
			var nb := _nearest(grid, ov, pos[i], 6, 1)
			var best := Vector3.ZERO
			for e in nb:
				var d := (pos[i] - ov[e[0]]).dot(on[e[0]])
				if d < oc[e[0]] and (oc[e[0]] - d) > best.length():
					best = on[e[0]] * (oc[e[0]] - d)
			push[i] = best
			if best != Vector3.ZERO:
				moved += 1
		for s in 2:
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
			pos[i] = pos[weld[i]]    # keep UV-seam twins together
		print("push-out pass %d: %d vertices inside" % [it, moved])
	fit["pos"] = pos


## Each cloth vertex takes the inverse-distance blend of its 4 nearest body vertices' weights (sleeves only from the
## same arm, the torso only from the torso), then two smoothing passes, then the 4 largest, normalised.
func _weights(fit: Dictionary) -> Array:
	var pos: PackedVector3Array = fit["pos"]
	var w_arm: PackedFloat32Array = fit["w_arm"]
	var adj: Array = fit["adj"]
	var lim := bleg if bottom_wear or boots else barm
	var grids := {
		1: _build_grid(bv, func(i): return lim[i] > 0.3 and bfinger[i] < 0.05),
		-1: _build_grid(bv, func(i): return lim[i] < -0.3 and bfinger[i] < 0.05),
		0: _build_grid(bv, func(i): return absf(lim[i]) < 0.7 and absf(barm[i]) < 0.7),
	}
	var ws := []
	ws.resize(pos.size())
	for i in pos.size():
		var key := 0
		if w_arm[i] > 0.5:
			key = 1 if pos[i].x > 0.0 else -1
		var nb := _nearest(grids[key], bv, pos[i], 4)
		if nb.is_empty():
			nb = _nearest(grids[key], bv, pos[i], 4, 5)
		var d := {}
		var tot := 0.0
		for e in nb:
			var f := 1.0 / maxf(e[1], 0.002)
			tot += f
			for k in bper:
				var w := bw[e[0] * bper + k]
				if w > 0.0:
					var bone := bb[e[0] * bper + k]
					if hips_bind >= 0 and bone in leg_bind and not bottom_wear and not boots:
						bone = hips_bind    # otherwise a raised knee lifts the front hem out over the thigh
					d[bone] = d.get(bone, 0.0) + w * f
		for bone in d:
			d[bone] /= tot
		ws[i] = d
	for s in 2:
		var nxt := []
		nxt.resize(ws.size())
		for i in ws.size():
			var d: Dictionary = (ws[i] as Dictionary).duplicate()
			for bone in d:
				d[bone] *= 0.5
			var share := 0.5 / maxf(adj[i].size(), 1)
			for j in adj[i]:
				for bone in ws[j]:
					d[bone] = d.get(bone, 0.0) + ws[j][bone] * share
			nxt[i] = d
		ws = nxt
	for i in ws.size():
		ws[i] = ws[weld[i]]
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	for d in ws:
		var pairs := []
		for bone in d:
			pairs.append([bone, d[bone]])
		pairs.sort_custom(func(a, b): return a[1] > b[1])
		var tot := 0.0
		for k in mini(4, pairs.size()):
			tot += pairs[k][1]
		for k in 4:
			bones.append(pairs[k][0] if k < pairs.size() else 0)
			weights.append(pairs[k][1] / tot if k < pairs.size() else 0.0)
	return [bones, weights]


## Body triangles whose three vertices all lie close under the cloth (and away from its openings).
func _hide(fit: Dictionary) -> PackedInt32Array:
	var pos: PackedVector3Array = fit["pos"]
	var grid := _build_grid(pos, func(_i): return true)
	var rim_pts := PackedVector3Array()
	var hem_pts := PackedVector3Array()
	var loops := _rims()
	var hem_y := INF
	var waist_y := INF    # trousers: lowest point of the waistband's top edge
	var top_y := -INF
	for loop in loops:
		hem_y = minf(hem_y, pos[loop[0]].y)
		top_y = maxf(top_y, pos[loop[0]].y)
	for loop in loops:
		var hem := absf(pos[loop[0]].y - hem_y) < 0.1 and not boots
		if bottom_wear and absf(pos[loop[0]].y - top_y) < 0.1:
			for i in loop:
				waist_y = minf(waist_y, pos[i].y)
		for i in loop:
			(hem_pts if hem else rim_pts).append(pos[i])
	var rim_grid := _build_grid(rim_pts, func(_i): return true)
	var hem_grid := _build_grid(hem_pts, func(_i): return true)
	# Tops: the collar's lip height per direction round the neck.
	var collar_bins := PackedFloat32Array()
	collar_bins.resize(COLLAR_BINS)
	collar_bins.fill(INF)
	var collar_y := INF
	var collar_c := Vector2.ZERO
	var collar_r := 0.0
	if not bottom_wear and not boots:
		var best: Array = []
		var best_y := -INF
		for loop in loops:
			var my := 0.0
			for i in loop:
				my += pos[i].y
			my /= loop.size()
			if my > best_y:
				best_y = my
				best = loop
		for i in best:
			collar_y = minf(collar_y, pos[i].y)
			collar_c += Vector2(pos[i].x, pos[i].z) / best.size()
		for i in best:
			collar_r = maxf(collar_r, Vector2(pos[i].x, pos[i].z).distance_to(collar_c))
		for i in best:
			var b := _collar_bin(Vector2(pos[i].x, pos[i].z) - collar_c)
			for d in [-1, 0, 1]:    # neighbours too, so a jagged tooth can't open a hole
				var k: int = (b + d + COLLAR_BINS) % COLLAR_BINS
				collar_bins[k] = minf(collar_bins[k], pos[i].y)
	var covered := PackedByteArray()
	covered.resize(bv.size())
	var body := (load(BODY) as PackedScene).instantiate()
	var mi: MeshInstance3D = body.find_children("*", "MeshInstance3D", true, false)[0]
	var buv: PackedVector2Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	var albedo := Image.load_from_file(ProjectSettings.globalize_path(BODY_ALBEDO))
	for i in bv.size():
		if bv[i].y > waist_y - HIDE_WAIST:
			continue
		var nb := _nearest(grid, pos, bv[i], 1)
		var flat := Vector2(bv[i].x, bv[i].z) - collar_c
		if collar_y < INF and flat.length() < collar_r:
			# Neck under the collar: keep the skin (the lip is jagged, so hiding it opens holes), but hide the
			# body's white undershirt, which would show in the gap; the shirt's inside shows there instead.
			var lip: float = collar_bins[_collar_bin(flat)]
			if bv[i].y > lip - HIDE_RIM:
				continue
			if bv[i].y > lip - COLLAR_BAND:
				var uv := buv[i]
				var c := albedo.get_pixel(clampi(int(uv.x * albedo.get_width()), 0, albedo.get_width() - 1),
						clampi(int(uv.y * albedo.get_height()), 0, albedo.get_height() - 1))
				if c.v > 0.62 and c.s < 0.2 and not nb.is_empty() and nb[0][1] < HIDE_DIST:
					covered[i] = 1
				continue
		if nb.is_empty() or nb[0][1] > HIDE_DIST:
			continue
		var off := pos[nb[0][0]] - bv[i]
		var along := off.dot(bn[i])
		if along < -0.005 or (off - bn[i] * along).length() > HIDE_LATERAL:
			continue
		var r := _nearest(rim_grid, rim_pts, bv[i], 1)
		if not r.is_empty() and r[0][1] < HIDE_RIM:
			continue
		r = _nearest(hem_grid, hem_pts, bv[i], 1, 3)
		if not r.is_empty() and r[0][1] < HIDE_HEM:
			continue
		covered[i] = 1
	var idx: PackedInt32Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	body.free()
	var hide := PackedInt32Array()
	for t in idx.size() / 3:
		if covered[idx[t * 3]] and covered[idx[t * 3 + 1]] and covered[idx[t * 3 + 2]]:
			hide.append(t)
	print("hides %d of %d body triangles" % [hide.size(), idx.size() / 3])
	return hide


func _collar_bin(d: Vector2) -> int:
	return int(floor((atan2(d.y, d.x) + PI) / TAU * COLLAR_BINS)) % COLLAR_BINS


func _save(name: String, fit: Dictionary, weights: Array, hide: PackedInt32Array) -> void:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = fit["pos"]
	a[Mesh.ARRAY_NORMAL] = fit["nrm"]
	a[Mesh.ARRAY_TEX_UV] = suv
	a[Mesh.ARRAY_BONES] = weights[0]
	a[Mesh.ARRAY_WEIGHTS] = weights[1]
	a[Mesh.ARRAY_INDEX] = sidx
	var st := SurfaceTool.new()
	st.create_from_arrays(a)
	st.generate_tangents()
	var mesh := st.commit()
	mesh.resource_name = name
	if boots:
		var merged := {}
		for t in hide:
			merged[t] = true
		for t in _under_boots(fit["shafts"], BOOT_HIDE_ABOVE):
			merged[t] = true
		hide = PackedInt32Array(merged.keys())
		hide.sort()
		print("boots hide %d body triangles in all" % hide.size())
	mesh.set_meta("hide_body", hide)
	if helmet:
		pass
	elif not boots:
		mesh.set_meta("leg_u" if bottom_wear else "sleeve_u", fit["u"])
	elif not (fit["tuck"] as Dictionary).is_empty():
		mesh.set_meta("tuck", fit["tuck"])
		var th := _under_boots(fit["shafts"], BLOUSE_UP + TUCK_HIDE_EXTRA)
		var ths := {}
		for id in fit["tuck"]:
			ths[id] = th
		mesh.set_meta("tuck_hide", ths)
		print("tucked legs hide %d body triangles" % th.size())
	ResourceSaver.save(mesh, out + name + ".res", ResourceSaver.FLAG_COMPRESS)
	print("saved %s.res: %d verts, %d tris, %s" % [name, sv.size(), sidx.size() / 3, mesh.get_aabb()])


## Writes (or refreshes) <id>.tres: the mesh, textures, slots, triangle count and covered regions are the fitter's;
## everything else (display name, layer, hides_slots, requires, tags) is kept from an existing one for hand editing.
func _write_part(id: String) -> void:
	var path := out + id + ".tres"
	var p: SoldierPart = load(path) if ResourceLoader.exists(path) else SoldierPart.new()
	p.id = StringName(id)
	if p.display_name == "":
		p.display_name = id.capitalize()
	if not ResourceLoader.exists(path):
		p.layer = SoldierPart.Layer.OUTER if boots or helmet else SoldierPart.Layer.BASE
		if shell and not slots.is_empty():
			p.layer = SoldierPart.Layer.ARMOUR if slots[0].begins_with("wrist") \
					else SoldierPart.Layer.ACCESSORY if slots[0] == "ears" \
					else SoldierPart.Layer.OUTER if slots[0] == "headgear" or slots[0].begins_with("glove") \
					else SoldierPart.Layer.BASE
	p.slots = slots
	p.mesh = ResourceLoader.load(out + id + ".res", "", ResourceLoader.CACHE_MODE_REPLACE)
	for pair in [["albedo", "_albedo.jpg"], ["normal", "_normal.jpg"]]:
		if ResourceLoader.exists(out + id + pair[1]):
			p.set(pair[0], load(out + id + pair[1]))
		else:
			print("%s%s is not imported yet: run --import, then -- --part %s" % [id, pair[1], id])
	p.tri_count = p.mesh.surface_get_array_index_len(0) / 3
	p.covers = BodyRegions.covered(body_mi.mesh, body_mi.skin, sk, p.mesh.get_meta("hide_body", PackedInt32Array()))
	ResourceSaver.save(p, path)
	print("saved %s.tres: slots %s, covers %s" % [id, slots, p.covers])


func _textures(name: String, mat: StandardMaterial3D) -> void:
	if mat == null:
		printerr("no material")
		return
	for pair in [[mat.albedo_texture, "_albedo.jpg"], [mat.normal_texture, "_normal.jpg"]]:
		if pair[0] == null:
			printerr("missing texture ", pair[1])
			continue
		var img: Image = (pair[0] as Texture2D).get_image()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGB8)
		img.resize(2048, 2048, Image.INTERPOLATE_LANCZOS)
		if pair[1] == "_albedo.jpg" and match_to != "":
			_match_albedo(img, match_to)
		img.save_jpg(out + name + pair[1], 0.9)
		print("saved ", name + pair[1])


## The fabric's mean colour (linear RGB), over pixels brighter than MATCH_FLOOR.
static func _fabric_mean(img: Image) -> Vector3:
	var d := img.get_data()
	var sum := Vector3.ZERO
	var n := 0
	var lut := PackedFloat32Array()
	for v in 256:
		lut.append(Color(v / 255.0, 0, 0).srgb_to_linear().r)
	for p in range(0, d.size(), 3 * 7):   # every 7th pixel is plenty for a mean
		var c := Vector3(lut[d[p]], lut[d[p + 1]], lut[d[p + 2]])
		if c.dot(Vector3(0.2126, 0.7152, 0.0722)) > MATCH_FLOOR:
			sum += c
			n += 1
	return sum / maxi(n, 1)


## Scales img (RGB8, sRGB) per channel in linear light so its fabric's mean colour is reference part `ref`'s.
## Shading and print detail keep their contrast; only the dye changes.
func _match_albedo(img: Image, ref: String) -> bool:
	var rp := PartCatalog.get_part(StringName(ref))
	if rp == null or rp.albedo == null:
		printerr("match: no part %s with an albedo" % ref)
		return false
	var ri := Image.load_from_file(ProjectSettings.globalize_path(rp.albedo.resource_path))
	if ri.is_compressed():
		ri.decompress()
	ri.clear_mipmaps()
	ri.convert(Image.FORMAT_RGB8)
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	img.convert(Image.FORMAT_RGB8)
	var want := _fabric_mean(ri)
	var have := _fabric_mean(img)
	var gain := want / have
	var luts := []
	for ch in 3:
		var lut := PackedByteArray()
		for v in 256:
			var lin := Color(v / 255.0, 0, 0).srgb_to_linear().r * gain[ch]
			lut.append(clampi(roundi(Color(minf(lin, 1.0), 0, 0).linear_to_srgb().r * 255.0), 0, 255))
		luts.append(lut)
	var d := img.get_data()
	for p in range(0, d.size(), 3):
		d[p] = luts[0][d[p]]
		d[p + 1] = luts[1][d[p + 1]]
		d[p + 2] = luts[2][d[p + 2]]
	img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGB8, d)
	print("match %s: fabric mean %s -> %s (gain %s)" % [ref, have, want, gain])
	return true


# --- helmet -------------------------------------------------------------------------------------------------------

## Below this fraction of the helmet's height, in front of the ears, is the hanging chin strap (it would cut the face);
## below the second, anywhere, the nape harness behind the ears (the back of the shell ends just above it).
const STRAP_CUT := 0.54
const NAPE_CUT := 0.36
## Skull to liner (negative: the pads, ~2 cm thick at the fitted scale, give this much), the lowest the front rim may sit
## (over the brow, eyes at ~0.79), and the scalp kept visible under the rim.
const HELMET_CLEAR := -0.012
const HELMET_FRONT_RIM := 0.825
## Seated: the liner ceiling within this of the top of the head (the smallest helmet that gets there wins).
const HELMET_SEATED := 0.006
const HELMET_HIDE_RIM := 0.015
const HELMET_BINS := 16


func _compact(keep: PackedInt32Array) -> void:
	var remap := {}
	var nv := PackedVector3Array()
	var nn := PackedVector3Array()
	var nu := PackedVector2Array()
	var ni := PackedInt32Array()
	for i in keep:
		if not remap.has(i):
			remap[i] = nv.size()
			nv.append(sv[i])
			nn.append(sn[i])
			nu.append(suv[i])
		ni.append(remap[i])
	sv = nv
	sn = nn
	suv = nu
	sidx = ni


## Some helmets (a MICH) model the retention harness inside the shell: a nape pad and straps well in from the wall,
## where the head goes. Each separate piece (welded by position) other than the shell whose median distance to the
## shell is over HARNESS_DEPTH (fraction of the helmet's width) is dropped; the pads, which line the wall, stay.
const HARNESS_DEPTH := 0.06


func _strip_harness(box: AABB) -> void:
	var tol := 0.001 * box.size.y
	var weldk := {}
	var parent := PackedInt32Array()
	parent.resize(sv.size())
	for i in sv.size():
		var key := Vector3i((sv[i] / tol).round())
		if not weldk.has(key):
			weldk[key] = i
		parent[i] = weldk[key]
	var find := func(x: int) -> int:
		while parent[x] != x:
			parent[x] = parent[parent[x]]
			x = parent[x]
		return x
	for t in sidx.size() / 3:
		var a: int = find.call(sidx[t * 3])
		for j in [1, 2]:
			var b: int = find.call(sidx[t * 3 + j])
			if a != b:
				parent[b] = a
	var tris := {}
	for t in sidx.size() / 3:
		var c: int = find.call(sidx[t * 3])
		if not tris.has(c):
			tris[c] = PackedInt32Array()
		tris[c].append(t)
	var shell: int = tris.keys()[0]
	for c in tris:
		if tris[c].size() > tris[shell].size():
			shell = c
	# Each other piece's triangles further than HARNESS_DEPTH from the shell's vertices (a grid of that cell size) go.
	var depth := HARNESS_DEPTH * box.size.x
	var grid := {}
	for t in tris[shell]:
		for j in 3:
			var p := sv[sidx[t * 3 + j]]
			var k := Vector3i((p / depth).floor())
			if not grid.has(k):
				grid[k] = PackedVector3Array()
			grid[k].append(p)
	var report := []
	var keep := PackedInt32Array()
	for c in tris:
		var list: PackedInt32Array = tris[c]
		var n := 0
		for t in list:
			if c != shell:
				var p := (sv[sidx[t * 3]] + sv[sidx[t * 3 + 1]] + sv[sidx[t * 3 + 2]]) / 3.0
				var k0 := Vector3i((p / depth).floor())
				var near := false
				for dx in range(-1, 2):
					for dy in range(-1, 2):
						for dz in range(-1, 2):
							if near or not grid.has(k0 + Vector3i(dx, dy, dz)):
								continue
							for q in grid[k0 + Vector3i(dx, dy, dz)]:
								if p.distance_squared_to(q) < depth * depth:
									near = true
									break
				if not near:
					continue
			keep.append_array([sidx[t * 3], sidx[t * 3 + 1], sidx[t * 3 + 2]])
			n += 1
		if c != shell:
			report.append("%d -> %d tris" % [list.size(), n])
	var before := sidx.size() / 3
	_compact(keep)
	print("helmet: pieces besides the shell (%d tris): %s; stripped the harness %d -> %d tris" % [
		tris[shell].size(), report, before, sidx.size() / 3])


func _helmet_bin(p: Vector3) -> int:
	return posmod(int(floor(atan2(p.x, p.z) / TAU * HELMET_BINS + 0.5)), HELMET_BINS)


## The straps and pads the cuts leave dangle under the shell: per angle, drop what hangs below the outer shell's own
## rim, then any small loose fragments.
func _trim_below_shell(box: AABB) -> void:
	const BINS := 48
	var rmax := PackedFloat32Array()
	rmax.resize(BINS)
	var bin_of := func(p: Vector3) -> int:
		return posmod(int(floor(atan2(p.x, p.z) / TAU * BINS + 0.5)), BINS)
	for p in sv:
		var k: int = bin_of.call(p)
		rmax[k] = maxf(rmax[k], Vector2(p.x, p.z).length())
	var rim := PackedFloat32Array()
	rim.resize(BINS)
	rim.fill(INF)
	for p in sv:
		var k: int = bin_of.call(p)
		if rmax[k] > 0.0 and Vector2(p.x, p.z).length() > rmax[k] - 0.05 * box.size.x:
			rim[k] = minf(rim[k], p.y)
	var margin := 0.012 * box.size.y
	var keep := PackedInt32Array()
	for t in sidx.size() / 3:
		var m := Vector3.ZERO
		for j in 3:
			m += sv[sidx[t * 3 + j]]
		m /= 3.0
		var k: int = bin_of.call(m)
		var inner := Vector2(m.x, m.z).length() < rmax[k] - 0.05 * box.size.x
		if m.y < rim[k] - margin or inner and m.y < rim[k] + 2.0 * margin:
			continue
		keep.append_array([sidx[t * 3], sidx[t * 3 + 1], sidx[t * 3 + 2]])
	var before := sidx.size() / 3
	_compact(keep)
	# Loose fragments: weld by position, flood the triangle graph, keep only sizeable pieces.
	var weld := {}
	var root := PackedInt32Array()
	root.resize(sv.size())
	for i in sv.size():
		var key := Vector3i((sv[i] / (0.001 * box.size.y)).round())
		if not weld.has(key):
			weld[key] = i
		root[i] = weld[key]
	var parent := []
	parent.resize(sv.size())
	for i in sv.size():
		parent[i] = i
	var find := func(x: int) -> int:
		while parent[x] != x:
			parent[x] = parent[parent[x]]
			x = parent[x]
		return x
	for t in sidx.size() / 3:
		var a: int = find.call(root[sidx[t * 3]])
		for j in [1, 2]:
			var b: int = find.call(root[sidx[t * 3 + j]])
			if a != b:
				parent[b] = a
	var size := {}
	for t in sidx.size() / 3:
		var c: int = find.call(root[sidx[t * 3]])
		size[c] = size.get(c, 0) + 1
	keep = PackedInt32Array()
	for t in sidx.size() / 3:
		if size[find.call(root[sidx[t * 3]])] >= 200:
			keep.append_array([sidx[t * 3], sidx[t * 3 + 1], sidx[t * 3 + 2]])
	var mid := sidx.size() / 3
	_compact(keep)
	print("helmet: trimmed below the shell %d -> %d, loose fragments -> %d tris" % [before, mid, sidx.size() / 3])


## Rigid on the Head bone. The liner's inside is profiled (per height band and angle, the nearest inward-facing surface
## to the vertical axis; above the lowest downward-facing point over the axis, nothing). For each scale, pitch and
## fore-aft offset the helmet is lowered onto the skull until a head vertex would press past HELMET_CLEAR into the liner;
## the smallest scale that seats (head top at the liner ceiling) with the front rim at or above HELMET_FRONT_RIM wins.
func _fit_helmet() -> Dictionary:
	var box := _aabb(sv)
	var axis := Vector3(box.get_center().x, 0.0, box.get_center().z)
	for i in sv.size():
		sv[i] -= axis
	var cut_y := box.position.y + STRAP_CUT * box.size.y
	var low_y := box.position.y + NAPE_CUT * box.size.y
	var keep := PackedInt32Array()
	for t in sidx.size() / 3:
		var m := (sv[sidx[t * 3]] + sv[sidx[t * 3 + 1]] + sv[sidx[t * 3 + 2]]) / 3.0
		if m.y < cut_y and m.z > -0.065 * box.size.z or m.y < low_y:
			continue
		keep.append_array([sidx[t * 3], sidx[t * 3 + 1], sidx[t * 3 + 2]])
	var before := sidx.size() / 3
	_compact(keep)
	print("helmet: cut the chin strap, %d -> %d tris" % [before, sidx.size() / 3])
	_trim_below_shell(box)
	_strip_harness(box)
	# Liner profile.
	var bh := box.size.y / 80.0
	var y0 := box.position.y
	var nb := 82
	var ceil_y := INF
	for i in sv.size():
		if sn[i].y < -0.5 and sv[i].y > box.get_center().y and Vector2(sv[i].x, sv[i].z).length() < 0.06 * box.size.x:
			ceil_y = minf(ceil_y, sv[i].y)
	var cb := int((ceil_y - y0) / bh)
	var r_in := []
	for b in nb:
		var row := PackedFloat32Array()
		row.resize(HELMET_BINS)
		row.fill(INF)
		r_in.append(row)
	for i in sv.size():
		var d := Vector2(sv[i].x, sv[i].z)
		if d.length() < 1e-4 or Vector2(sn[i].x, sn[i].z).dot(d.normalized()) > -0.3:
			continue
		var b := int((sv[i].y - y0) / bh)
		var k := _helmet_bin(sv[i])
		r_in[b][k] = minf(r_in[b][k], d.length())
	var rim_b := PackedInt32Array()
	rim_b.resize(HELMET_BINS)
	for k in HELMET_BINS:
		rim_b[k] = cb
		for b in cb:
			if r_in[b][k] < INF:
				rim_b[k] = b
				break
		for b in range(rim_b[k] + 1, cb):
			if r_in[b][k] == INF:
				r_in[b][k] = r_in[b - 1][k]
	print("helmet liner: ceiling %.3f, rim band per bin %s (band %.4f)" % [ceil_y, rim_b, bh])
	# The head: vertices mostly on the Head bone.
	var head := PackedVector3Array()
	var head_i := PackedInt32Array()
	var head_top := -INF
	for i in bv.size():
		var w := 0.0
		for k in bper:
			if bb[i * bper + k] == head_bind:
				w += bw[i * bper + k]
		if w > 0.5:
			head.append(bv[i])
			head_i.append(i)
			head_top = maxf(head_top, bv[i].y)
	var sample := PackedVector3Array()
	var stride := maxi(1, head.size() / 900)
	for i in range(0, head.size(), stride):
		sample.append(head[i])
	var front := PackedVector3Array()
	for p in sv:
		if absf(p.x) < 0.08 * box.size.x and p.z > 0.0:
			front.append(p)
	var tx := _bone("Head").x
	var fits := func(pts: PackedVector3Array, s: float, rot: Basis, t: Vector3) -> bool:
		var inv := rot.inverse()
		for h in pts:
			var l: Vector3 = inv * (h - t) / s
			var b := int(floor((l.y - y0) / bh))
			if b < 0:
				continue
			if b >= cb:
				return false
			var k := _helmet_bin(l)
			if b < rim_b[k]:
				continue
			if Vector2(l.x, l.z).length() + HELMET_CLEAR / s > r_in[b][k]:
				return false
		return true
	var seat := func(pts: PackedVector3Array, s: float, rot: Basis, tz: float) -> float:
		var lo := head_top - box.end.y * s
		var hi := head_top - y0 * s + 0.02
		for it in 16:
			var mid := (lo + hi) * 0.5
			if fits.call(pts, s, rot, Vector3(tx, mid, tz)):
				hi = mid
			else:
				lo = mid
		return hi
	print("head: %d vertices (%d sampled), top %.3f" % [head.size(), sample.size(), head_top])
	var best := {}
	var s := 0.12
	while s <= 0.2001 and best.is_empty():
		var row := "s %.4f:" % s
		for pitch in [-8.0, -4.0, 0.0, 4.0, 8.0]:
			var rot := Basis(Vector3.RIGHT, deg_to_rad(pitch))
			var row_gap := INF
			var row_rim := 0.0
			for j in 9:
				var tz := -0.05 + j * 0.01
				var ty: float = seat.call(sample, s, rot, tz)
				var rim := INF
				for p in front:
					rim = minf(rim, (rot * (p * s)).y + ty)
				var gap: float = (rot * Vector3(0.0, ceil_y * s, 0.0)).y + ty - head_top
				if gap < row_gap:
					row_gap = gap
					row_rim = rim
				var score := gap + absf(pitch) * 0.0005
				if gap <= HELMET_SEATED and rim >= HELMET_FRONT_RIM and (best.is_empty() or score < best["score"]):
					best = {"s": s, "pitch": pitch, "tz": tz, "ty": ty, "score": score}
			row += "  p%+.0f gap %.3f rim %.3f" % [pitch, row_gap, row_rim]
		print(row)
		s += 0.0025
	if best.is_empty():
		printerr("helmet: no seat keeps the front rim above ", HELMET_FRONT_RIM)
		quit(1)
		return {}
	var rot: Basis = Basis(Vector3.RIGHT, deg_to_rad(best["pitch"]))
	var ty: float = seat.call(head, best["s"], rot, best["tz"])    # every head vertex clear, not just the sample
	var t := Vector3(tx, ty, best["tz"])
	var out := PackedVector3Array()
	var nrm := PackedVector3Array()
	var low := INF
	var rim := INF
	for i in sv.size():
		out.append(rot * (sv[i] * best["s"]) + t)
		nrm.append((rot * sn[i]).normalized())
		low = minf(low, out[i].y)
	for p in front:
		rim = minf(rim, (rot * (p * best["s"]) + t).y)
	print("helmet: scale %.4f, pitch %+.0f deg, at %s; front rim %.3f, lowest %.3f, liner top %.3f (head top %.3f)" % [
		best["s"], best["pitch"], t, rim, low, (rot * (Vector3(0, ceil_y, 0) * best["s"]) + t).y, head_top])
	# Hide the scalp well inside the shell.
	var inv := rot.inverse()
	var covered := PackedByteArray()
	covered.resize(bv.size())
	var margin := int(ceil(HELMET_HIDE_RIM / (best["s"] * bh)))
	for i in head_i:
		var l: Vector3 = inv * (bv[i] - t) / best["s"]
		var b := int(floor((l.y - y0) / bh))
		if b >= rim_b[_helmet_bin(l)] + margin:
			covered[i] = 1
	var body := (load(BODY) as PackedScene).instantiate()
	var mi: MeshInstance3D = body.find_children("*", "MeshInstance3D", true, false)[0]
	var idx: PackedInt32Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	var hide := PackedInt32Array()
	for tr in idx.size() / 3:
		if covered[idx[tr * 3]] and covered[idx[tr * 3 + 1]] and covered[idx[tr * 3 + 2]]:
			hide.append(tr)
	print("hides %d of %d body triangles" % [hide.size(), idx.size() / 3])
	return {"pos": out, "nrm": nrm, "hide": hide}
