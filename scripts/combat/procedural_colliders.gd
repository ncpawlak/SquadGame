class_name ProceduralColliders
extends RefCounted
## Live-fire collision for the hand-built (procedural) props, fitted to what is drawn instead of the sim rect box: the
## gap under a table or a truck, the window of a market stall, the rails of a ranch fence, a tree trunk with a soft
## crown. Specs are per model id (ProceduralSpecsCover / World / Vehicles), written in the coordinates the model was
## built in, and placed exactly like PropColliders places a Meshy model (same placement, pick, fit, copies).
## A part is a Dictionary:
##   {"m": material, "box": AABB}                    axis-aligned box
##   {"m": material, "cyl": Vector3 base, "r", "h"}   upright cylinder
##   {"m": material, "hull": PackedVector3Array}      convex hull
##   {"m": material, "aabb": true}                    the model's bounding box
##   {"m": material, "convex": true}                  the model's convex hull
## `"span": true` on a part of a TILE_X model emits it once over the whole run instead of once per tile (a wall body, a
## fence panel): far fewer shapes, same surface.
## One StaticBody3D per material (rounds read the material off the body): the first is the returned root, the rest are
## its children. Movement keeps the sim rect (FpsArena puts it on CombatLayers.MOVE_BLOCK), so only rounds see these.

static var _cache := {}   # model id -> Array of parts


## The spec of model `id`, or [] when it has none (then the caller keeps the rect box).
static func parts(id: String) -> Array:
	if not _cache.has(id):
		var p := ProceduralSpecsCover.parts(id)
		if p.is_empty():
			p = ProceduralSpecsWorld.parts(id)
		if p.is_empty():
			p = ProceduralSpecsVehicles.parts(id)
		_cache[id] = p
	return _cache[id]


## The compound for `model` placed by `pl` (PropFitter.placement) at fitted height `h`, or null without a spec.
static func build(model: PropModel, pl: Dictionary, h: float) -> StaticBody3D:
	var spec := parts(model.id)
	if spec.is_empty():
		return null
	var locals := PropFitter.fit(model.size, pl["L"], pl["W"], h, model.fit_mode)
	var bodies := {}
	var root: StaticBody3D = null
	for part: Dictionary in spec:
		var m: StringName = part["m"]
		if not bodies.has(m):
			var b := StaticBody3D.new()
			b.collision_layer = CombatLayers.WORLD_SOLID
			CombatMaterial.tag(b, m)
			b.name = String(m)
			if root == null:
				root = b
				root.transform = pl["base"]
			else:
				root.add_child(b)
			bodies[m] = b
		var into: StaticBody3D = bodies[m]
		if part.get("span", false) and model.fit_mode == PropSpec.Fit.TILE_X and locals.size() > 1:
			var s := locals[0].basis.get_scale()
			var run := Transform3D(Basis.from_scale(Vector3(float(pl["L"]) / model.size.x, s.y, s.z)), Vector3.ZERO)
			_emit(into, model, part, run)
		else:
			for local: Transform3D in locals:
				_emit(into, model, part, local)
	root.set_meta(&"procedural_id", model.id)
	return root


static func _emit(into: Node, model: PropModel, part: Dictionary, local: Transform3D) -> void:
	if part.has("aabb") or part.has("convex"):
		for cs: CollisionShape3D in PropColliders.shapes(model, "convex" if part.has("convex") else "box", local):
			into.add_child(cs)
		return
	var xf := local * model.norm_xf
	var b := xf.basis
	var sc := Vector3(b.x.length(), b.y.length(), b.z.length())
	var rot := b.orthonormalized()
	if part.has("box"):
		var a: AABB = part["box"]
		var bx := BoxShape3D.new()
		bx.size = a.size * sc
		into.add_child(PropColliders._cs(bx, Transform3D(rot, xf * a.get_center())))
	elif part.has("cyl"):
		var base: Vector3 = part["cyl"]
		var hh: float = part["h"]
		var cy := CylinderShape3D.new()
		cy.radius = float(part["r"]) * minf(sc.x, sc.z)
		cy.height = hh * sc.y
		into.add_child(PropColliders._cs(cy, Transform3D(rot, xf * (base + Vector3(0, hh * 0.5, 0)))))
	else:
		var src: PackedVector3Array = part["hull"]
		var pts := PackedVector3Array()
		pts.resize(src.size())
		for i in src.size():
			pts[i] = xf * src[i]
		var cv := ConvexPolygonShape3D.new()
		cv.points = pts
		into.add_child(PropColliders._cs(cv, Transform3D()))


# --- spec helpers (model-build coordinates: +X long, +Y up, origin at the bottom centre) --------------------------

## Box standing on `bottom` (its bottom centre), like the prop kits' box().
static func box(m: StringName, bottom: Vector3, size: Vector3, span := false) -> Dictionary:
	var d := {"m": m, "box": AABB(bottom - Vector3(size.x * 0.5, 0.0, size.z * 0.5), size)}
	if span:
		d["span"] = true
	return d


## Box between two corners.
static func span_box(m: StringName, a: Vector3, b: Vector3, span := false) -> Dictionary:
	var d := {"m": m, "box": AABB(a, Vector3.ZERO).expand(b)}
	if span:
		d["span"] = true
	return d


static func cyl(m: StringName, base: Vector3, r: float, h: float) -> Dictionary:
	return {"m": m, "cyl": base, "r": r, "h": h}


static func hull(m: StringName, pts: PackedVector3Array, span := false) -> Dictionary:
	var d := {"m": m, "hull": pts}
	if span:
		d["span"] = true
	return d


## Prism along X from x0 to x1 of a (z, y) profile (sandbags, jersey barrier, car cabin side).
static func prism_x(m: StringName, prof: Array, x0: float, x1: float, span := false) -> Dictionary:
	var pts := PackedVector3Array()
	for x in [x0, x1]:
		for p: Vector2 in prof:
			pts.append(Vector3(x, p.y, p.x))
	return hull(m, pts, span)


## Prism across Z (half width `hw`) of an (x, y) side profile, optionally narrower (`hw_top`) at the top.
static func prism_z(m: StringName, prof: Array, hw: float, hw_top := -1.0) -> Dictionary:
	var pts := PackedVector3Array()
	var lo := 1.0e9
	var hi := -1.0e9
	for p: Vector2 in prof:
		lo = minf(lo, p.y)
		hi = maxf(hi, p.y)
	for p: Vector2 in prof:
		var w := hw if hw_top < 0.0 else lerpf(hw, hw_top, (p.y - lo) / maxf(hi - lo, 0.001))
		pts.append(Vector3(p.x, p.y, w))
		pts.append(Vector3(p.x, p.y, -w))
	return hull(m, pts)


## A tapered round limb from `a` to `b` (trunks, lying drums, wheels): two hexagon rings.
static func limb(m: StringName, a: Vector3, b: Vector3, ra: float, rb: float) -> Dictionary:
	var ax := (b - a).normalized()
	var u := ax.cross(Vector3.UP if absf(ax.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := ax.cross(u)
	var pts := PackedVector3Array()
	for i in 6:
		var t := TAU * i / 6.0
		var d := u * cos(t) + v * sin(t)
		pts.append(a + d * ra)
		pts.append(b + d * rb)
	return hull(m, pts)


## A rounded crown: three hexagon rings around `c` (half extents rx across, ry up).
static func blob(m: StringName, c: Vector3, rx: float, ry: float) -> Dictionary:
	var pts := PackedVector3Array([c + Vector3(0, ry, 0), c - Vector3(0, ry, 0)])
	for k in 3:
		var y := (k - 1) * ry * 0.6
		var r := rx * (1.0 if k == 1 else 0.8)
		for i in 6:
			var t := TAU * (i + 0.5 * k) / 6.0
			pts.append(c + Vector3(cos(t) * r, y, sin(t) * r))
	return hull(m, pts)


## A box turned by `xf` (its centre transform) as a hull: rotated parts survive the fit's non-uniform scale.
static func obox(m: StringName, xf: Transform3D, size: Vector3) -> Dictionary:
	var pts := PackedVector3Array()
	var h := size * 0.5
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				pts.append(xf * Vector3(sx * h.x, sy * h.y, sz * h.z))
	return hull(m, pts)
