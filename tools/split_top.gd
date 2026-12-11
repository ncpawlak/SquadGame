extends SceneTree
## Splits a fitted top (a part filling torso + sleeve_L + sleeve_R that carries the fitter's "sleeve_u") into a torso
## part and, per side, sleeve parts in the standard cuts (CUTS), so each arm can be dressed on its own:
##   godot --headless --path . --script res://tools/split_top.gd -- <top part id>
## Writes <id>_torso into parts/torso/ and <id>_sleeve_<cut>_<L|R> into parts/sleeve/ (.res + .tres, sharing the top's
## textures), and sets the top's split_into to the torso and long sleeves (what SoldierLoadout swaps it for when one
## sleeve changes). Then run --import.
##
## A torso and sleeves from the same top meet exactly: both are clipped along the armhole (where the cloth's arm-bone
## skin weight crosses ARMHOLE), computing the same new vertices on the cut edges, so the seam is a smooth shared ring.
## A cut sleeve is clipped at its SeamRings ring (new vertices on the cut edges, so the edge is a clean ring) and gets a
## band round the edge: a deep fold for a rolled sleeve, a narrow hem for a short one. Its texture is taken from the
## fabric that was cut away, as a real roll is. Each part hides only the body triangles under the cloth it keeps; the
## top's hidden triangles are shared out by the nearest cloth vertex.

const BODY := "res://assets/characters/soldier/soldier_base_body.scn"
## ring: the SeamRings.ARM ring the sleeve ends on; band / thick: the height and thickness of the band round the cut
## (metres, 0 for none).
const CUTS := {
	"long": {"ring": "wrist", "band": 0.0, "thick": 0.0, "name": "Long sleeve"},
	"rolled": {"ring": "mid_forearm", "band": 0.07, "thick": 0.01, "name": "Rolled sleeve"},
	"short": {"ring": "mid_bicep", "band": 0.014, "thick": 0.004, "name": "Short sleeve"},
}
## Skin this close (metres along the arm) above a cut stays drawn: the cut edge lies over it with ease, and a hole there
## would show more than skin under cloth.
const KEEP_SKIN := 0.015
## Body triangles find their cloth within this grid (metres per cell, cells searched each way).
const CELL := 0.03
const REACH := 2
## Band UVs jumping further than this across one quad (a texture island's edge) are held to one side's.
const UV_JUMP := 0.05
## The armhole: arm-bone skin weight at which the torso ends and a sleeve begins (the fitter's own sleeve/torso split).
const ARMHOLE := 0.15

var src: SoldierPart
var V: PackedVector3Array
var N: PackedVector3Array
var T: PackedFloat32Array
var UV: PackedVector2Array
var B: PackedInt32Array
var W: PackedFloat32Array
var I: PackedInt32Array
var U: PackedFloat32Array
var skel: Skeleton3D
var body: MeshInstance3D
var front_sign := 1.0   # sign of the top's (cross(e1, e2) . normal): its front-face winding
var tri_side := PackedInt32Array()   # per top triangle: the side its centre is on (1 left / +x, -1 right)
var AL := PackedFloat32Array()       # per top vertex: skin weight on the left arm's bones
var AR := PackedFloat32Array()       # ... and the right's
var owner := PackedInt32Array()      # per hidden body triangle (in hide order): 0, 1, -1
var owner_u := PackedFloat32Array()  # its nearest cloth's sleeve_u
var hide := PackedInt32Array()


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("usage: -- <top part id>")
		quit(1)
		return
	src = PartCatalog.get_part(StringName(args[0]))
	if src == null or not src.mesh.has_meta("sleeve_u"):
		printerr("no fitted top %s (needs a part with sleeve_u)" % args[0])
		quit(1)
		return
	var root := (load(BODY) as PackedScene).instantiate()
	skel = root.find_children("*", "Skeleton3D", true, false)[0]
	body = skel.find_children("*", "MeshInstance3D", false, false)[0]
	var a := src.mesh.surface_get_arrays(0)
	V = a[Mesh.ARRAY_VERTEX]
	N = a[Mesh.ARRAY_NORMAL]
	T = a[Mesh.ARRAY_TANGENT]
	UV = a[Mesh.ARRAY_TEX_UV]
	B = a[Mesh.ARRAY_BONES]
	W = a[Mesh.ARRAY_WEIGHTS]
	I = a[Mesh.ARRAY_INDEX]
	U = src.mesh.get_meta("sleeve_u")
	hide = src.mesh.get_meta("hide_body", PackedInt32Array())
	_classify()
	_share_hide()
	var id := String(src.id)
	var made := PackedStringArray()
	made.append(_write(id + "_torso", "torso", "%s (torso)" % src.display_name, _sub(0, 2.0, 0.0, 0.0), _hide_for(0, INF),
			PackedStringArray(), PackedStringArray(["torso"])))
	for side in [1, -1]:
		var sfx := "L" if side > 0 else "R"
		for cut in CUTS:
			var c: Dictionary = CUTS[cut]
			var cu := SeamRings.arm_u(skel, side, c["ring"]) if c["ring"] != "wrist" else 2.0
			var lb := _arm_len(side)
			made.append(_write("%s_sleeve_%s_%s" % [id, cut, sfx], "sleeve_" + sfx, "%s (%s)" % [c["name"], sfx],
					_sub(side, cu, c["band"], c["thick"]), _hide_for(side, cu - KEEP_SKIN / lb),
					PackedStringArray(["wrist_" + sfx]) if cut == "long" else PackedStringArray(), PackedStringArray([cut])))
	src.split_into = PackedStringArray([id + "_torso", id + "_sleeve_long_L", id + "_sleeve_long_R"])
	ResourceSaver.save(src, src.resource_path)
	print("split %s into %s" % [id, made])
	root.free()
	quit()


func _arm_len(side: int) -> float:
	var c := SeamRings.arm_chain(skel, side)
	return c[0].distance_to(c[1]) + c[1].distance_to(c[2])


## Each top triangle's side (by its centre's x) and each vertex's skin weight on that side's arm bones (upper arm, forearm,
## hand). The armhole is where that weight crosses ARMHOLE: the torso and the sleeves are both clipped along it, so they
## share one smooth seam instead of a staircase of whole triangles.
var arm := {}   # body skin bind index -> 1 left arm / -1 right arm


func _classify() -> void:
	var skin: Skin = body.skin
	for b in skin.get_bind_count():
		var n := skin.get_bind_name(b)
		if n == "":
			n = skel.get_bone_name(skin.get_bind_bone(b))
		if (n.contains("Arm") or n.contains("Hand")) and not n.contains("Shoulder"):
			arm[b] = 1 if n.contains("Left") else -1
	AL.resize(V.size())
	AR.resize(V.size())
	for i in V.size():
		var l := 0.0
		var r := 0.0
		for k in 4:
			var s: int = arm.get(B[i * 4 + k], 0)
			if s > 0:
				l += W[i * 4 + k]
			elif s < 0:
				r += W[i * 4 + k]
		AL[i] = l
		AR[i] = r
	tri_side.resize(I.size() / 3)
	for t in I.size() / 3:
		var c := V[I[t * 3]] + V[I[t * 3 + 1]] + V[I[t * 3 + 2]]
		tri_side[t] = 1 if c.x >= 0.0 else -1
	var e := (V[I[1]] - V[I[0]]).cross(V[I[2]] - V[I[0]])
	front_sign = signf(e.dot(N[I[0]] + N[I[1]] + N[I[2]]))


## The top's hidden body triangles: a sleeve's are those with any vertex past the armhole (by the body's own arm
## weight, the field the cloth is clipped on), so the torso hides only skin it covers whole and can be worn without
## sleeves; how far down the arm each lies is its nearest cloth's sleeve_u.
func _share_hide() -> void:
	var ba := body.mesh.surface_get_arrays(0)
	var bb: PackedInt32Array = ba[Mesh.ARRAY_BONES]
	var bw: PackedFloat32Array = ba[Mesh.ARRAY_WEIGHTS]
	var bl := PackedFloat32Array()
	var br := PackedFloat32Array()
	var nb := bb.size() / (ba[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	bl.resize(bb.size() / nb)
	br.resize(bb.size() / nb)
	for i in bl.size():
		for k in nb:
			var s: int = arm.get(bb[i * nb + k], 0)
			if s > 0:
				bl[i] += bw[i * nb + k]
			elif s < 0:
				br[i] += bw[i * nb + k]
	var grid := {}
	for i in V.size():
		var k := Vector3i((V[i] / CELL).floor())
		if not grid.has(k):
			grid[k] = PackedInt32Array()
		grid[k].append(i)
	var bv: PackedVector3Array = body.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var bi: PackedInt32Array = body.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	owner.resize(hide.size())
	owner_u.resize(hide.size())
	for h in hide.size():
		var t := hide[h]
		var c := (bv[bi[t * 3]] + bv[bi[t * 3 + 1]] + bv[bi[t * 3 + 2]]) / 3.0
		var k0 := Vector3i((c / CELL).floor())
		var best := -1
		var bd := INF
		for x in range(-REACH, REACH + 1):
			for y in range(-REACH, REACH + 1):
				for z in range(-REACH, REACH + 1):
					for i in grid.get(k0 + Vector3i(x, y, z), PackedInt32Array()):
						var d := c.distance_squared_to(V[i])
						if d < bd:
							bd = d
							best = i
		owner_u[h] = U[best] if best >= 0 and U[best] >= 0.0 else -1.0
		var l := 0.0
		var r := 0.0
		for j in 3:
			l = maxf(l, bl[bi[t * 3 + j]])
			r = maxf(r, br[bi[t * 3 + j]])
		if maxf(l, r) < ARMHOLE:
			owner[h] = 0
		else:
			owner[h] = 1 if l >= r else -1


## The hidden body triangles a part keeps covered: its side's, under cloth with sleeve_u below `below`.
func _hide_for(side: int, below: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for h in hide.size():
		if owner[h] == side and (side == 0 or owner_u[h] < below):
			out.append(hide[h])
	out.sort()
	return out


# --- building a part's mesh ---------------------------------------------------------------------------------------

var _v: PackedVector3Array
var _n: PackedVector3Array
var _t: PackedFloat32Array
var _uv: PackedVector2Array
var _b: PackedInt32Array
var _w: PackedFloat32Array
var _u: PackedFloat32Array
var _i: PackedInt32Array
var _al: PackedFloat32Array   # per new vertex: left / right arm weight (AL / AR, interpolated on clipped edges)
var _ar: PackedFloat32Array
var _key: PackedStringArray   # per new vertex: what it is (a top vertex, or where a clip crosses an edge), for sharing
var _map := {}


func _begin() -> void:
	_v = PackedVector3Array()
	_n = PackedVector3Array()
	_t = PackedFloat32Array()
	_uv = PackedVector2Array()
	_b = PackedInt32Array()
	_w = PackedFloat32Array()
	_u = PackedFloat32Array()
	_i = PackedInt32Array()
	_al = PackedFloat32Array()
	_ar = PackedFloat32Array()
	_key = PackedStringArray()
	_map = {}


func _add(p: Vector3, n: Vector3, tan: Vector4, uv: Vector2, bones: PackedInt32Array, wts: PackedFloat32Array, u: float,
		al := 0.0, ar := 0.0, key := "") -> int:
	_v.append(p)
	_n.append(n)
	_t.append_array([tan.x, tan.y, tan.z, tan.w])
	_uv.append(uv)
	_b.append_array(bones)
	_w.append_array(wts)
	_u.append(u)
	_al.append(al)
	_ar.append(ar)
	_key.append(key)
	return _v.size() - 1


func _tan(i: int) -> Vector4:
	return Vector4(T[i * 4], T[i * 4 + 1], T[i * 4 + 2], T[i * 4 + 3])


## The new index of top vertex i (copied on first use).
func _keep(i: int) -> int:
	var key := str(i)
	if not _map.has(key):
		_map[key] = _add(V[i], N[i], _tan(i), UV[i], B.slice(i * 4, i * 4 + 4), W.slice(i * 4, i * 4 + 4), U[i], AL[i], AR[i], key)
	return _map[key]


## The field a clip works on, per new vertex: 0 sleeve_u (torso as 0), 1 left arm weight, -1 right.
func _field(f: int, p: int) -> float:
	return maxf(_u[p], 0.0) if f == 0 else _al[p] if f > 0 else _ar[p]


## The point where new edge p - q crosses field f = cut. One per edge (by the endpoints' keys, so neighbouring triangles,
## and the torso and sleeve on either side of a seam, compute exactly the same point).
func _cross(p: int, q: int, f: int, cut: float) -> int:
	if _key[p] > _key[q]:
		var s := p
		p = q
		q = s
	var key := "%d@%s|%s" % [f, _key[p], _key[q]]
	if _map.has(key):
		return _map[key]
	var fp := _field(f, p)
	var fq := _field(f, q)
	var t := clampf((cut - fp) / (fq - fp), 0.0, 1.0) if fq != fp else 0.5
	var tp := Vector4(_t[p * 4], _t[p * 4 + 1], _t[p * 4 + 2], _t[p * 4 + 3])
	var tq := Vector4(_t[q * 4], _t[q * 4 + 1], _t[q * 4 + 2], _t[q * 4 + 3])
	var tv := Vector3(tp.x, tp.y, tp.z).lerp(Vector3(tq.x, tq.y, tq.z), t).normalized()
	var wsum := {}
	for k in 4:
		wsum[_b[p * 4 + k]] = wsum.get(_b[p * 4 + k], 0.0) + _w[p * 4 + k] * (1.0 - t)
		wsum[_b[q * 4 + k]] = wsum.get(_b[q * 4 + k], 0.0) + _w[q * 4 + k] * t
	var order := wsum.keys()
	order.sort_custom(func(a, b): return wsum[a] > wsum[b] or (wsum[a] == wsum[b] and a < b))
	var bones := PackedInt32Array()
	var wts := PackedFloat32Array()
	var total := 0.0
	for k in 4:
		bones.append(order[k] if k < order.size() else 0)
		wts.append(wsum[order[k]] if k < order.size() else 0.0)
		total += wts[k]
	for k in 4:
		wts[k] /= total
	var u := lerpf(maxf(_u[p], 0.0), maxf(_u[q], 0.0), t) if _u[p] >= 0.0 or _u[q] >= 0.0 else -1.0
	var n := _add(_v[p].lerp(_v[q], t), _n[p].lerp(_n[q], t).normalized(), Vector4(tv.x, tv.y, tv.z, tp.w),
			_uv[p].lerp(_uv[q], t), bones, wts, u, lerpf(_al[p], _al[q], t), lerpf(_ar[p], _ar[q], t), key)
	_map[key] = n
	return n


## Clips polygon `poly` (new indices) to field f <= cut (`below`) or >= cut. Returns [polygon, per point: whether the
## edge from it to the next lies along the cut].
func _clip(poly: Array, f: int, cut: float, below: bool) -> Array:
	var out := []
	var on := []
	for k in poly.size():
		var a: int = poly[k]
		var b: int = poly[(k + 1) % poly.size()]
		var ina := _field(f, a) <= cut if below else _field(f, a) >= cut
		var inb := _field(f, b) <= cut if below else _field(f, b) >= cut
		if ina:
			out.append(a)
			on.append(false)
		if ina != inb:
			out.append(_cross(a, b, f, cut))
			on.append(ina)
	return [out, on]


## The part of the top on `side` (0 the torso), clipped at the armhole, a sleeve also to sleeve_u <= cu, with a band of
## height `band` round that cut.
func _sub(side: int, cu: float, band: float, thick: float) -> ArrayMesh:
	_begin()
	var cut_edges := []    # [new index a, new index b] along the sleeve_u cut, in winding order
	for t in I.size() / 3:
		var ts := tri_side[t]
		if side != 0 and ts != side:
			continue
		var poly: Array = _clip([_keep(I[t * 3]), _keep(I[t * 3 + 1]), _keep(I[t * 3 + 2])], ts, ARMHOLE, side == 0)[0]
		var on := []
		on.resize(poly.size())
		on.fill(false)
		if side != 0 and poly.size() >= 3 and cu < 1.5:
			var c: Array = _clip(poly, 0, cu, true)
			poly = c[0]
			on = c[1]
		if poly.size() < 3:
			continue
		for k in range(1, poly.size() - 1):
			_i.append_array([poly[0], poly[k], poly[k + 1]])
		for k in poly.size():
			if on[k]:
				cut_edges.append([poly[k], poly[(k + 1) % poly.size()]])
	if band > 0.0 and not cut_edges.is_empty():
		_band(side, cu, band, thick, cut_edges)
	_compact()

	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = _v
	a[Mesh.ARRAY_NORMAL] = _n
	a[Mesh.ARRAY_TANGENT] = _t
	a[Mesh.ARRAY_TEX_UV] = _uv
	a[Mesh.ARRAY_BONES] = _b
	a[Mesh.ARRAY_WEIGHTS] = _w
	a[Mesh.ARRAY_INDEX] = _i
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	m.set_meta("sleeve_u", _u)
	print("  side %d to u %.3f: %d verts, %d tris, %d cut edges" % [side, cu, _v.size(), _i.size() / 3, cut_edges.size()])
	return m


## Drops the new vertices no triangle uses (top vertices copied before their triangle was clipped away).
func _compact() -> void:
	var used := PackedInt32Array()
	used.resize(_v.size())
	used.fill(-1)
	var keep := PackedInt32Array()
	for k in _i.size():
		if used[_i[k]] < 0:
			used[_i[k]] = keep.size()
			keep.append(_i[k])
		_i[k] = used[_i[k]]
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var t := PackedFloat32Array()
	var uv := PackedVector2Array()
	var b := PackedInt32Array()
	var w := PackedFloat32Array()
	var u := PackedFloat32Array()
	for o in keep:
		v.append(_v[o])
		n.append(_n[o])
		t.append_array(_t.slice(o * 4, o * 4 + 4))
		uv.append(_uv[o])
		b.append_array(_b.slice(o * 4, o * 4 + 4))
		w.append_array(_w.slice(o * 4, o * 4 + 4))
		u.append(_u[o])
	_v = v
	_n = n
	_t = t
	_uv = uv
	_b = b
	_w = w
	_u = u


## [point, unit tangent (shoulder -> wrist)] at arc length s along the arm chain (extrapolated past the ends).
func _along(chain: PackedVector3Array, s: float) -> Array:
	var l0 := chain[0].distance_to(chain[1])
	if s <= l0:
		var d := (chain[1] - chain[0]) / l0
		return [chain[0] + d * s, d]
	var d := (chain[2] - chain[1]).normalized()
	return [chain[1] + d * (s - l0), d]


## The band round a cut sleeve's edge. Profile per cut vertex, as (distance toward the shoulder, radius over the cut's):
## the cut edge, the fold under it, up the outside to `band`, over the top and back in under itself. Lifted clear of
## the sleeve above the cut (its widest point within the band, near that direction) so no cloth pokes through.
func _band(side: int, cu: float, band: float, thick: float, edges: Array) -> void:
	var chain := SeamRings.arm_chain(skel, side)
	var lb := _arm_len(side)
	var arc := cu * lb
	# The sleeve (all of it, cut or kept) for the lift and the cut-away fabric's UVs.
	var sv := PackedInt32Array()
	for i in V.size():
		if U[i] >= 0.0 and (V[i].x >= 0.0) == (side > 0):
			sv.append(i)
	var profile := [Vector2(0.0, 0.0), Vector2(-thick * 0.6, thick * 0.5), Vector2(0.0, thick), Vector2(band, thick),
			Vector2(band + thick * 0.5, thick * 0.4), Vector2(band, 0.0)]
	var cols := {}   # new cut index -> [positions, normals, uvs]
	for e in edges:
		for c in e:
			if cols.has(c):
				continue
			var p := _v[c]
			var at := _along(chain, arc)
			var ax: Vector3 = at[1]
			var rv: Vector3 = p - (at[0] as Vector3)
			rv -= ax * rv.dot(ax)
			var r0 := rv.length()
			var rd := rv / maxf(r0, 1e-4)
			# Widest sleeve above the cut near this direction.
			var lift := 0.0
			for i in sv:
				var s := U[i] * lb
				if s > arc or s < arc - band - thick:
					continue
				var o: Array = _along(chain, s)
				var q: Vector3 = V[i] - (o[0] as Vector3)
				q -= (o[1] as Vector3) * q.dot(o[1])
				if q.normalized().dot(rd) > 0.9:
					lift = maxf(lift, q.length() - r0)
			var ps := PackedVector3Array()
			var ns := PackedVector3Array()
			var uvs := PackedVector2Array()
			for k in profile.size():
				var pr: Vector2 = profile[k]
				var up := lift if k >= 2 else lift * 0.5 if k == 1 else 0.0
				var o: Array = _along(chain, arc - pr.x)
				ps.append(p if k == 0 else (o[0] as Vector3) + rd * (r0 + up + pr.y))
				ns.append([ax * 0.7 - rd * 0.3, ax, rd + ax * 0.5, rd - ax * 0.5, -ax, -ax - rd * 0.5][k].normalized())
				# The sleeve's fabric a band's height above this point (the cut-away fabric and the band's own strip run into pockets
				# and elbow patches), so the roll repeats the sleeve's pattern.
				var f: Array = _along(chain, maxf(arc - band - maxf(pr.x, 0.0), 0.0))
				var want: Vector3 = (f[0] as Vector3) + rd * r0
				var best := sv[0]
				var bd := INF
				for i in sv:
					if U[i] * lb > arc:
						continue
					var d := want.distance_squared_to(V[i])
					if d < bd:
						bd = d
						best = i
				uvs.append(_uv[c] if k == 0 else UV[best])
			cols[c] = [ps, ns, uvs]
	for e in edges:
		var ca: Array = cols[e[0]]
		var cb: Array = cols[e[1]]
		var uva: PackedVector2Array = ca[2]
		var uvb: PackedVector2Array = (cb[2] as PackedVector2Array).duplicate()
		for k in uva.size():
			if uva[k].distance_to(uvb[k]) > UV_JUMP:
				uvb = uva
				break
		var ia := PackedInt32Array()
		var ib := PackedInt32Array()
		var tan := Vector4(_t[e[0] * 4], _t[e[0] * 4 + 1], _t[e[0] * 4 + 2], _t[e[0] * 4 + 3])
		for k in uva.size():
			ia.append(_add(ca[0][k], ca[1][k], tan, uva[k], _b.slice(e[0] * 4, e[0] * 4 + 4), _w.slice(e[0] * 4, e[0] * 4 + 4), cu))
			ib.append(_add(cb[0][k], cb[1][k], tan, uvb[k], _b.slice(e[1] * 4, e[1] * 4 + 4), _w.slice(e[1] * 4, e[1] * 4 + 4), cu))
		for k in uva.size() - 1:
			for tri in [[ia[k], ib[k], ib[k + 1]], [ia[k], ib[k + 1], ia[k + 1]]]:
				var g := (_v[tri[1]] - _v[tri[0]]).cross(_v[tri[2]] - _v[tri[0]])
				if signf(g.dot(_n[tri[0]] + _n[tri[1]] + _n[tri[2]])) != front_sign:
					tri = [tri[0], tri[2], tri[1]]
				_i.append_array(tri)


func _write(id: String, slot: String, display: String, mesh: ArrayMesh, hidden: PackedInt32Array,
		hides_slots: PackedStringArray, tags: PackedStringArray) -> String:
	var dir := SoldierPart.folder_for(StringName(slot))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	mesh.resource_name = id
	mesh.set_meta("hide_body", hidden)
	ResourceSaver.save(mesh, dir + id + ".res", ResourceSaver.FLAG_COMPRESS)
	var path := dir + id + ".tres"
	var p: SoldierPart = load(path) if ResourceLoader.exists(path) else SoldierPart.new()
	p.id = StringName(id)
	if p.display_name == "":
		p.display_name = display
	p.slots = PackedStringArray([slot])
	p.mesh = ResourceLoader.load(dir + id + ".res", "", ResourceLoader.CACHE_MODE_REPLACE)
	p.albedo = src.albedo
	p.normal = src.normal
	p.layer = src.layer
	p.hides_slots = hides_slots
	p.tags = tags
	p.tri_count = mesh.surface_get_array_index_len(0) / 3
	p.covers = BodyRegions.covered(body.mesh, body.skin, skel, hidden)
	ResourceSaver.save(p, path)
	print("saved %s: %d tris, hides %d body tris, covers %s" % [id, p.tri_count, hidden.size(), p.covers])
	return id
