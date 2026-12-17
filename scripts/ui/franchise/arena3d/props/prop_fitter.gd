class_name PropFitter
extends RefCounted
## Pure maths: where a prop goes and how an arbitrary model is scaled and oriented onto a sim rect.
## The placement rule (hash, yaw, fronts facing the field) is the same one Arena3DProps.add uses, so a
## swapped prop stands exactly where, and faces the way, the procedural one did.

const FRONT_KINDS: Array[StringName] = [&"bleachers", &"dugout", &"stall", &"cabana"]
## Never stretch a TILE_X module by more than this much, or add another tile.
const MAX_TILE_STRETCH := 1.35
## GRID never lays out more than this many rows of a model (e.g. 2 rows of a 4-drum row = 8 drums).
const GRID_MAX_ROWS := 2


static func hash_of(c: Vector2) -> int:
	return absi((int(roundf(c.x * 10.0)) * 73856093) ^ (int(roundf(c.y * 10.0)) * 19349663))


## Frame of the prop on the floor: origin at the rect centre, local +x along the long side.
## Returns {"base": Transform3D, "L": float, "W": float, "rnd": float, "hash": int}.
static func placement(kind: StringName, r: Rect2) -> Dictionary:
	var c := r.get_center()
	var long_x := r.size.x >= r.size.y
	var hh := hash_of(c)
	var yaw := 0.0 if long_x else PI * 0.5
	if (hh / 1000) % 2 == 0:
		yaw += PI
	if kind in FRONT_KINDS:
		if long_x:
			yaw = 0.0 if c.y >= 0.0 else PI
		else:
			yaw = PI * 0.5 if c.x >= 0.0 else -PI * 0.5
	return {
		"base": Transform3D(Basis(Vector3.UP, yaw), Vector3(c.x, 0.0, c.y)),
		"L": maxf(r.size.x, r.size.y), "W": minf(r.size.x, r.size.y),
		"rnd": float(hh % 1000) / 1000.0, "hash": hh,
	}


## Local transforms (relative to the placement base) that put `n` copies of a model of bounding size
## `native` (X long, Y up, origin bottom-centre) on an L x W footprint.
## `height` < 0 keeps the model's own proportions (height scaled by the XZ mean).
static func fit(native: Vector3, L: float, W: float, height: float, mode: int) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var nx := maxf(native.x, 0.001)
	var nz := maxf(native.z, 0.001)
	var ny := maxf(native.y, 0.001)
	match mode:
		PropSpec.Fit.UNIFORM:
			var s := minf(L / nx, W / nz)
			var sy := s if height < 0.0 else height / ny
			out.append(Transform3D(Basis.from_scale(Vector3(s, sy, s)), Vector3.ZERO))
		PropSpec.Fit.TILE_X:
			var n := maxi(1, roundi(L / nx))
			# Keep every tile within MAX_TILE_STRETCH of its native length.
			while L / n > nx * MAX_TILE_STRETCH:
				n += 1
			while n > 1 and L / n < nx / MAX_TILE_STRETCH:
				n -= 1
			var tile := L / n
			var sz := W / nz
			var sy := (tile / nx + sz) * 0.5 if height < 0.0 else height / ny
			for k in n:
				out.append(Transform3D(Basis.from_scale(Vector3(tile / nx, sy, sz)), Vector3(-L * 0.5 + (k + 0.5) * tile, 0, 0)))
		PropSpec.Fit.GRID:
			# True proportions, never stretched to the rect: stacked in layers up to the height (drum walls), with
			# one uniform scale so the layers end exactly at it (close to 1: the layer count is rounded).
			var layers := 1 if height < 0.0 else maxi(1, ceili(height / ny - 0.15))
			var s := 1.0 if height < 0.0 else height / (layers * ny)
			var cols := maxi(1, roundi(L / (nx * s)))
			var rows := clampi(floori(W / (nz * s) + 0.15), 1, GRID_MAX_ROWS)
			for i in cols:
				for j in rows:
					for k in layers:
						var b := Basis.from_scale(Vector3(s, s, s))
						if (i + j + k) % 2 == 1:
							b = Basis(Vector3.UP, PI) * b
						var at := Vector3((i - (cols - 1) * 0.5) * nx * s, k * ny * s, (j - (rows - 1) * 0.5) * nz * s)
						out.append(Transform3D(b, at))
		_:
			var sx := L / nx
			var sz := W / nz
			var sy := (sx + sz) * 0.5 if height < 0.0 else height / ny
			out.append(Transform3D(Basis.from_scale(Vector3(sx, sy, sz)), Vector3.ZERO))
	return out


## Pivot correction for a raw model AABB: rotates so the long side is X (when `auto_long`), then moves the
## bottom centre to the origin. Returns the Transform3D to bake into the mesh, plus the resulting size.
static func normalise(aabb: AABB, pre: Basis, auto_long: bool) -> Dictionary:
	var rot := pre
	var box := Transform3D(rot, Vector3.ZERO) * aabb
	if auto_long and box.size.z > box.size.x * 1.05:
		rot = Basis(Vector3.UP, PI * 0.5) * rot
		box = Transform3D(rot, Vector3.ZERO) * aabb
	var c := box.position + Vector3(box.size.x * 0.5, 0.0, box.size.z * 0.5)
	return {"xf": Transform3D(rot, -(Vector3(c.x, box.position.y, c.z))), "size": box.size}


## Fitted height of a prop in metres, or -1 to keep the model's proportions. Same per-prop variation as the
## procedural props: walls 3.0-3.5 m by hash, crates never taller than 0.85 x their long side.
static func height_for(kind: StringName, model_height: float, L: float, rnd: float) -> float:
	if model_height < 0.0:
		return -1.0
	if kind == &"wall":
		return model_height + (rnd - 0.5) * 0.5
	if kind == &"crate":
		return minf(model_height, L * 0.85)
	return model_height
