class_name FloorPaint
extends RefCounted
## The floor paint layer: a per-field grid of 0.5 m cells, each holding a material id and a 0..1 coverage (1 = solid,
## lower = a thinner, worn edge cell). Decals (dirt, grass, boards, water, pad) are stamped into it with the SAME calls a
## future map-builder brush would use (`stamp` = round brush, `stamp_rect` = rectangle), then the 3D arena turns the
## grid into a small mask texture that the floor shader reads. Purely cosmetic: nothing here touches the sim.
##
## Look: every patch gets a ragged boundary from three octaves of deterministic value noise, a chunky stepped edge at the
## cell size, scattered stray cells just outside, and a dithered fade (solid and thin cells mixed) just inside. Overlapping
## patches of one material merge; a different material replaces where the newcomer is at least as solid.
##
## Determinism: no engine RNG. Every choice is an integer hash of (seed, cell); seeds come from the field id and the
## decal index (`from_arena`) or from whatever the brush passes in.
##
## Texture layout (RGBA8, nearest filter, one texel per cell, row 0 at z = -half.y):
##   R = material id (see Mat), G = coverage 0..255, B = plank direction (0 = along x, 255 = along z), A = tone seed.

enum Mat { NONE, DIRT, GRASS, BOARDS, WATER, PAD, INTERIOR }

const CELL := 0.5
const KIND_MAT := {&"dirt": Mat.DIRT, &"grass": Mat.GRASS, &"boards": Mat.BOARDS, &"water": Mat.WATER, &"pad": Mat.PAD}

var half := Vector2(48.0, 30.0)
var cols := 192
var rows := 120
var mat := PackedByteArray()
var cov := PackedByteArray()
var dir := PackedByteArray()
var tone := PackedByteArray()


func _init(p_half := Vector2(48.0, 30.0)) -> void:
	half = p_half
	cols = int(round(half.x * 2.0 / CELL))
	rows = int(round(half.y * 2.0 / CELL))
	for a in [mat, cov, dir, tone]:
		a.resize(cols * rows)


## Every decal prop of `arena` (rect + kind), stamped in order with seeds from the field id and the decal index.
## Pads tinted "interior" use the warm interior material.
static func from_arena(arena: ArenaMap) -> FloorPaint:
	var fp := FloorPaint.new(ArenaMap.HALF)
	var base := arena.id.hash()
	var i := 0
	for p in arena.props:
		var k: StringName = p["k"]
		if not KIND_MAT.has(k):
			continue
		var m: int = KIND_MAT[k]
		if k == &"pad" and str(p.get("color", "")) == "interior":
			m = Mat.INTERIOR
		fp.stamp_rect(m, p["rect"], base * 31 + i * 7919 + 17)
		i += 1
	return fp


## Round brush: paint `material` around `centre` (field metres, x/z) out to `radius` with a ragged edge.
## `ragged` = edge wobble in metres at radius 1 (scaled with the radius); `strays` = stray-cell odds just outside (0..1).
func stamp(material: int, centre: Vector2, radius: float, seed_i := 1, ragged := 0.3, strays := 0.18) -> void:
	var amp := clampf(ragged * maxf(radius, 1.0), 0.2, 3.0)
	var reach := radius + amp + 0.7
	_each_cell(Rect2(centre - Vector2.ONE * reach, Vector2.ONE * reach * 2.0), func(cx: int, cz: int, c: Vector2) -> void:
		var sd := c.distance_to(centre) - radius
		_paint(cx, cz, c, material, sd, amp, strays, seed_i, 0.0))


## Rectangle brush (what decals use): `rect` in field metres.
func stamp_rect(material: int, rect: Rect2, seed_i := 1, ragged := -1.0, strays := -1.0) -> void:
	var crisp := material == Mat.PAD or material == Mat.INTERIOR or material == Mat.BOARDS
	var short := minf(rect.size.x, rect.size.y)
	var amp := ragged if ragged >= 0.0 else (0.12 if crisp else clampf(0.2 * short, 0.3, 1.8))
	var st := strays if strays >= 0.0 else (0.0 if crisp else (0.1 if short < 4.0 else 0.2))
	var along_z := 255.0 if rect.size.y > rect.size.x else 0.0
	var grow := Rect2(rect.position - Vector2.ONE * (amp + 1.0), rect.size + Vector2.ONE * (amp + 1.0) * 2.0)
	_each_cell(grow, func(cx: int, cz: int, c: Vector2) -> void:
		var dx := maxf(maxf(rect.position.x - c.x, c.x - rect.end.x), 0.0)
		var dz := maxf(maxf(rect.position.y - c.y, c.y - rect.end.y), 0.0)
		var sd: float
		if dx > 0.0 or dz > 0.0:
			sd = Vector2(dx, dz).length()
		else:
			sd = -minf(minf(c.x - rect.position.x, rect.end.x - c.x), minf(c.y - rect.position.y, rect.end.y - c.y))
		_paint(cx, cz, c, material, sd, amp, st, seed_i, along_z))


## Number of painted cells, and painted cells of one material.
func painted_cells(material := -1) -> int:
	var n := 0
	for i in mat.size():
		if cov[i] > 0 and (material < 0 or mat[i] == material):
			n += 1
	return n


## Cells that have a painted neighbour of a different state: the length of the paint boundary in cell edges.
func perimeter_edges() -> int:
	var n := 0
	for z in rows:
		for x in cols:
			var a := _on(x, z)
			if x + 1 < cols and a != _on(x + 1, z):
				n += 1
			if z + 1 < rows and a != _on(x, z + 1):
				n += 1
	return n


func cell_center(cx: int, cz: int) -> Vector2:
	return Vector2(-half.x + (cx + 0.5) * CELL, -half.y + (cz + 0.5) * CELL)


func material_at(p: Vector2) -> int:
	var cx := int(floor((p.x + half.x) / CELL))
	var cz := int(floor((p.y + half.y) / CELL))
	if cx < 0 or cz < 0 or cx >= cols or cz >= rows:
		return Mat.NONE
	var i := cz * cols + cx
	return mat[i] if cov[i] > 0 else Mat.NONE


func build_texture() -> ImageTexture:
	var data := PackedByteArray()
	data.resize(cols * rows * 4)
	for i in cols * rows:
		var on := cov[i] > 0
		data[i * 4] = mat[i] if on else 0
		data[i * 4 + 1] = cov[i]
		data[i * 4 + 2] = dir[i]
		data[i * 4 + 3] = tone[i]
	return ImageTexture.create_from_image(Image.create_from_data(cols, rows, false, Image.FORMAT_RGBA8, data))


# --- internals ------------------------------------------------------------------------------

func _on(x: int, z: int) -> bool:
	return cov[z * cols + x] > 0


func _each_cell(area: Rect2, fn: Callable) -> void:
	var x0 := maxi(0, int(floor((area.position.x + half.x) / CELL)))
	var x1 := mini(cols - 1, int(floor((area.end.x + half.x) / CELL)))
	var z0 := maxi(0, int(floor((area.position.y + half.y) / CELL)))
	var z1 := mini(rows - 1, int(floor((area.end.y + half.y) / CELL)))
	for cz in range(z0, z1 + 1):
		for cx in range(x0, x1 + 1):
			fn.call(cx, cz, cell_center(cx, cz))


## One cell of a stamp. `sd` = signed distance of the cell centre to the ideal shape (negative inside).
func _paint(cx: int, cz: int, c: Vector2, material: int, sd: float, amp: float, strays: float, seed_i: int, along_z: float) -> void:
	# Ragged boundary: three octaves of value noise move the edge by up to +-amp.
	var n := 0.5 * _vnoise(c / 3.2, seed_i) + 0.3 * _vnoise(c / 1.3, seed_i + 11) + 0.2 * _vnoise(c / 0.55, seed_i + 23)
	n = clampf((n - 0.5) * 1.9 + 0.5, 0.0, 1.0)   # noise clusters around 0.5: stretch it so the edge really wanders
	var eff := sd + (n * 2.0 - 1.0) * amp
	var h := _hash(cx, cz, seed_i + 5)
	var coverage := 0.0
	var fw := minf(1.0, 0.4 + amp)
	if eff < 0.0:
		coverage = 1.0
		if eff > -fw:
			# Dithered fade just inside the edge: solid cells mixed with thin ones, more thin toward the border.
			coverage = 1.0 if h < (-eff / fw) * 1.1 else 0.42 + 0.3 * _hash(cx, cz, seed_i + 9)
	elif strays > 0.0 and eff < 0.9:
		# Scattered stray cells just outside.
		if h < strays * (1.0 - eff / 0.9):
			coverage = 0.3 + 0.3 * _hash(cx, cz, seed_i + 13)
	if coverage <= 0.0:
		return
	var i := cz * cols + cx
	var old_cov := cov[i] / 255.0
	var same := mat[i] == material
	if same or old_cov == 0.0 or coverage >= old_cov * 0.8:
		cov[i] = int(round(maxf(coverage, old_cov if same else 0.0) * 255.0))
		mat[i] = material
		dir[i] = int(along_z)
		tone[i] = int(_hash(cx / 6, cz / 6, seed_i + 31) * 255.0)


static func _hash(x: int, z: int, s: int) -> float:
	var h := (x * 374761393 + z * 668265263 + s * 2246822519) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	h = h ^ (h >> 16)
	return float(h & 0xffff) / 65535.0


static func _vnoise(p: Vector2, s: int) -> float:
	var ix := int(floor(p.x))
	var iz := int(floor(p.y))
	var fx := p.x - ix
	var fz := p.y - iz
	fx = fx * fx * (3.0 - 2.0 * fx)
	fz = fz * fz * (3.0 - 2.0 * fz)
	var a := _hash(ix, iz, s)
	var b := _hash(ix + 1, iz, s)
	var c := _hash(ix, iz + 1, s)
	var d := _hash(ix + 1, iz + 1, s)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fz)
