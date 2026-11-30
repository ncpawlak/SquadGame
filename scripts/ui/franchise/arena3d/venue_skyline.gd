class_name VenueSkyline
extends RefCounted
## The horizon behind the stands, one intentional silhouette per surface, in three depth rings so the layers read:
##   turf     rolling hills, a dense treeline, farmhouses, a water tower and wind turbines
##   concrete a downtown skyline with setbacks, spires and glass towers
##   asphalt  an industrial yard: warehouses, silos, smokestacks, gantry cranes, container stacks
##   sand     dunes and mesas behind a flat-roofed town with domes, minarets, tanks and palms
## Vertex alpha 1 = facade with windows (venue_skyline.gdshader), alpha 0 = no windows. Everything lies at least ~75 m
## from the field centre line on both axes, outside the stands (to z = 41, towers to z = 45).
## Colours are pulled toward the weather haze by the shader, so near rings stay crisp and far rings fade.

const SEED := 4242


static func build(b: Arena3DBatch, surface: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	match surface:
		"turf":
			_countryside(b, rng)
		"sand":
			_desert_town(b, rng)
		"asphalt":
			_industrial(b, rng)
		_:
			_city(b, rng)


static func _at(a: float, rx: float, rz: float, rng: RandomNumberGenerator, jitter := 0.3) -> Transform3D:
	var pos := Vector3(cos(a) * rx, 0, sin(a) * rz)
	return Transform3D(Basis(Vector3.UP, a + rng.randf_range(-jitter, jitter)), pos)


static func _nw(c: Color) -> Color:
	return Color(c.r, c.g, c.b, 0.0)


static func _wd(c: Color) -> Color:
	return Color(c.r, c.g, c.b, 1.0)


# --- concrete: downtown ---------------------------------------------------------------------

static func _city(b: Arena3DBatch, rng: RandomNumberGenerator) -> void:
	var rings := [[150.0, 118.0, 46, 16.0, 52.0], [205.0, 160.0, 54, 30.0, 86.0], [265.0, 205.0, 60, 46.0, 130.0]]
	for ri in rings.size():
		var r: Array = rings[ri]
		for k in int(r[2]):
			var a := TAU * k / float(r[2]) + rng.randf_range(-0.03, 0.03)
			var xf := _at(a, r[0] * rng.randf_range(0.97, 1.12), r[1] * rng.randf_range(0.97, 1.12), rng)
			var w := rng.randf_range(12.0, 26.0)
			var d := rng.randf_range(10.0, 20.0)
			var h := rng.randf_range(float(r[3]), float(r[4]))
			var g := rng.randf_range(0.3, 0.46)
			var kind := rng.randi() % 5
			var tone := Color(g * 0.92, g * 1.0, g * 1.12)
			if kind == 0:
				tone = Color(0.24, 0.42, 0.5).lerp(Color(0.5, 0.62, 0.68), rng.randf() * 0.5)      # glass tower
			elif kind == 1:
				tone = Color(0.46, 0.34, 0.28).lerp(Color(0.6, 0.5, 0.42), rng.randf() * 0.5)      # brick
			b.box(xf, Vector3.ZERO, Vector3(w, h, d), _wd(tone))
			# Setback crown, roof plant, spire.
			var crown := h * rng.randf_range(0.12, 0.3)
			b.box(xf, Vector3(0, h, 0), Vector3(w * 0.7, crown, d * 0.7), _wd(tone.darkened(0.08)))
			b.box(xf, Vector3(0, h + crown, 0), Vector3(w * 0.35, 2.2, d * 0.35), _nw(tone.darkened(0.3)))
			if rng.randf() < 0.35:
				b.cyl(xf, Vector3(0, h + crown + 2.2, 0), 0.35, rng.randf_range(6.0, 14.0), _nw(Color(0.55, 0.57, 0.6)))
			# Flat roof slab so the top reads lighter than the facades.
			b.box(xf, Vector3(0, h - 0.1, 0), Vector3(w + 0.4, 0.5, d + 0.4), _nw(tone.lightened(0.15)))


# --- asphalt: industrial yard ----------------------------------------------------------------

static func _industrial(b: Arena3DBatch, rng: RandomNumberGenerator) -> void:
	var steel := Color(0.46, 0.48, 0.5)
	var rust := Color(0.5, 0.3, 0.22)
	var rings := [[135.0, 108.0, 34], [190.0, 150.0, 40], [250.0, 195.0, 44]]
	for ri in rings.size():
		var r: Array = rings[ri]
		for k in int(r[2]):
			var a := TAU * k / float(r[2]) + rng.randf_range(-0.04, 0.04)
			var xf := _at(a, r[0] * rng.randf_range(0.97, 1.1), r[1] * rng.randf_range(0.97, 1.1), rng, 0.5)
			var pick := rng.randf()
			if pick < 0.38:      # warehouse with a roof ridge and loading doors
				var w := rng.randf_range(26.0, 44.0)
				var d := rng.randf_range(16.0, 24.0)
				var h := rng.randf_range(9.0, 15.0)
				var wall := Color(0.5, 0.52, 0.55).lerp(Color(0.62, 0.5, 0.4), rng.randf() * 0.6)
				b.box(xf, Vector3.ZERO, Vector3(w, h, d), _wd(wall))
				b.box(xf, Vector3(0, h, 0), Vector3(w + 0.6, 1.2, d * 0.5), _nw(wall.darkened(0.25)))
				b.box(xf, Vector3(0, h + 1.2, 0), Vector3(w * 0.85, 1.4, d * 0.18), _nw(wall.lightened(0.1)))
				for dr in 3:
					b.box(xf, Vector3(-w * 0.3 + dr * w * 0.3, 0, -d * 0.5 - 0.05), Vector3(4.6, 4.4, 0.2), _nw(Color(0.25, 0.27, 0.3)))
			elif pick < 0.55:    # silo cluster
				var n := 2 + rng.randi() % 3
				for s in n:
					var rad := rng.randf_range(3.6, 5.6)
					var h := rng.randf_range(20.0, 32.0)
					var o := Vector3(s * rad * 2.1, 0, rng.randf_range(-2, 2))
					b.cyl(xf, o, rad, h, _nw(Color(0.7, 0.71, 0.72).lerp(rust, rng.randf() * 0.3)))
					b.add("cone", xf * Transform3D(Basis.from_scale(Vector3(rad * 2.1, 4.0, rad * 2.1)), o + Vector3(0, h + 2.0, 0)), _nw(Color(0.45, 0.47, 0.5)))
			elif pick < 0.7:     # smokestack, red and white bands
				var h := rng.randf_range(50.0, 80.0) * (1.0 + 0.2 * ri)
				b.cyl(xf, Vector3.ZERO, 3.0, h * 0.4, _nw(Color(0.8, 0.8, 0.8)))
				b.cyl(xf, Vector3(0, h * 0.4, 0), 2.7, h * 0.2, _nw(Color(0.75, 0.2, 0.18)))
				b.cyl(xf, Vector3(0, h * 0.6, 0), 2.4, h * 0.2, _nw(Color(0.8, 0.8, 0.8)))
				b.cyl(xf, Vector3(0, h * 0.8, 0), 2.1, h * 0.2, _nw(Color(0.75, 0.2, 0.18)))
				b.box(xf, Vector3(0, 0, 0), Vector3(9.0, 6.0, 9.0), _wd(Color(0.48, 0.48, 0.5)))
			elif pick < 0.86:    # gantry crane
				var span := rng.randf_range(24.0, 36.0)
				var hh := rng.randf_range(20.0, 28.0)
				for s in [-1.0, 1.0]:
					b.box(xf, Vector3(s * span * 0.5, 0, 0), Vector3(1.4, hh, 1.4), _nw(Color(0.9, 0.7, 0.12)))
					b.box(xf, Vector3(s * span * 0.5, 0, 6), Vector3(1.4, hh, 1.4), _nw(Color(0.9, 0.7, 0.12)))
				b.box(xf, Vector3(0, hh, 0), Vector3(span + 4.0, 1.8, 2.2), _nw(Color(0.9, 0.7, 0.12)))
				b.box(xf, Vector3(0, hh, 6), Vector3(span + 4.0, 1.8, 2.2), _nw(Color(0.9, 0.7, 0.12)))
				b.box(xf, Vector3(span * 0.15, hh - 3.0, 3), Vector3(3.0, 3.0, 8.0), _nw(Color(0.2, 0.22, 0.25)))
				# container stack below the crane.
				for cx in 4:
					for cy in 2:
						var cc: Color = [Color(0.7, 0.25, 0.2), Color(0.2, 0.4, 0.62), Color(0.78, 0.6, 0.18), Color(0.3, 0.5, 0.35)][(cx + cy + k) % 4]
						b.box(xf, Vector3(-span * 0.3 + cx * 6.4, cy * 2.7, 3.0), Vector3(6.0, 2.6, 2.5), _nw(cc))
			else:                # pipe rack and tank
				b.cyl(xf, Vector3.ZERO, 7.0, 9.0, _nw(steel.lightened(0.15)))
				b.box(xf, Vector3(0, 9.0, 0), Vector3(14.6, 0.6, 14.6), _nw(steel.darkened(0.2)))
				b.box(xf, Vector3(16, 6.0, 0), Vector3(22.0, 0.8, 1.0), _nw(rust))
				b.box(xf, Vector3(16, 4.0, 0), Vector3(22.0, 0.8, 1.0), _nw(rust.darkened(0.2)))


# --- turf: countryside ------------------------------------------------------------------------

static func _countryside(b: Arena3DBatch, rng: RandomNumberGenerator) -> void:
	# Far hills, then nearer, greener ones.
	for ri in 2:
		var n := 14 if ri == 0 else 12
		for k in n:
			var a := TAU * (k + rng.randf() * 0.5) / float(n)
			var rad := 310.0 if ri == 0 else 225.0
			var pos := Vector3(cos(a) * rad * 1.15, -2.0, sin(a) * rad * 0.9)
			var sx := rng.randf_range(70.0, 130.0)
			var sy := rng.randf_range(18.0, 40.0) * (1.4 if ri == 0 else 1.0)
			var c := Color(0.32, 0.45, 0.4).lerp(Color(0.38, 0.5, 0.36), rng.randf()) if ri == 0 else Color(0.22, 0.4, 0.22).lerp(Color(0.3, 0.46, 0.24), rng.randf())
			b.sphere(Transform3D(Basis(Vector3.UP, a), pos), Vector3.ZERO, Vector3(sx, sy, sx * 0.7), _nw(c))
	# Treeline: two staggered rows of clumps.
	for row in 2:
		var n := 52
		for k in n:
			var a := TAU * (k + 0.5 * row) / float(n) + rng.randf_range(-0.02, 0.02)
			var rx := (118.0 if row == 0 else 140.0) * rng.randf_range(0.97, 1.15)
			var rz := (92.0 if row == 0 else 112.0) * rng.randf_range(0.97, 1.15)
			var xf := _at(a, rx, rz, rng, 0.0)
			var tint := rng.randf()
			var clump := 3
			for j in clump:
				var o := Vector3(rng.randf_range(-7, 7), 0, rng.randf_range(-6, 6))
				var hgt := rng.randf_range(12.0, 22.0)
				var gcol := Color(0.1, 0.25, 0.13).lerp(Color(0.2, 0.36, 0.16), tint)
				var trunk := Color(0.26, 0.19, 0.13)
				if rng.randf() < 0.55:       # conifer: three stacked cones
					b.cyl(xf, o, 0.7, 3.5, _nw(trunk))
					for s in 3:
						var f := 1.0 - s * 0.25
						b.add("cone", xf * Transform3D(Basis.from_scale(Vector3(8.0 * f, hgt * 0.4, 8.0 * f)), o + Vector3(0, 3.5 + hgt * (0.17 + s * 0.2), 0)), _nw(gcol.darkened(s * 0.05)))
				else:                        # broadleaf: lumpy crown
					b.cyl(xf, o, 0.8, hgt * 0.45, _nw(trunk))
					b.sphere(xf, o + Vector3(0, hgt * 0.65, 0), Vector3(5.5, hgt * 0.32, 5.5), _nw(gcol.lightened(0.08)))
					b.sphere(xf, o + Vector3(2.4, hgt * 0.55, 1.2), Vector3(3.6, hgt * 0.2, 3.6), _nw(gcol))
	# Farmhouses and barns with pitched roofs.
	for k in 9:
		var a := TAU * (k + rng.randf()) / 9.0
		var xf := _at(a, 175.0 * rng.randf_range(0.95, 1.1), 140.0 * rng.randf_range(0.95, 1.1), rng, 0.6)
		var barn := k % 2 == 0
		var wc := Color(0.62, 0.2, 0.16) if barn else Color(0.85, 0.82, 0.74)
		var w := 16.0 if barn else 11.0
		b.box(xf, Vector3.ZERO, Vector3(w, 7.0, 9.0), _wd(wc))
		b.add("pyr", xf * Transform3D(Basis(Vector3.UP, PI * 0.25) * Basis.from_scale(Vector3(w * 1.05, 4.0, 13.0)), Vector3(0, 9.0, 0)), _nw(Color(0.3, 0.26, 0.24) if barn else Color(0.55, 0.28, 0.2)))
	# Landmarks: water tower, church spire, wind turbines.
	var wt := Transform3D(Basis(Vector3.UP, 0.5), Vector3(-150, 0, -125))
	for s in 4:
		var ang := s * PI * 0.5 + PI * 0.25
		b.box(wt, Vector3(cos(ang) * 3.0, 0, sin(ang) * 3.0), Vector3(0.8, 22.0, 0.8), _nw(Color(0.5, 0.5, 0.52)))
	b.cyl(wt, Vector3(0, 22, 0), 6.0, 7.0, _nw(Color(0.78, 0.78, 0.8)))
	b.add("cone", wt * Transform3D(Basis.from_scale(Vector3(12.5, 4.0, 12.5)), Vector3(0, 31.0, 0)), _nw(Color(0.5, 0.52, 0.55)))
	var ch := Transform3D(Basis(Vector3.UP, 0.2), Vector3(135, 0, 150))
	b.box(ch, Vector3.ZERO, Vector3(10.0, 12.0, 20.0), _wd(Color(0.82, 0.78, 0.7)))
	b.box(ch, Vector3(0, 0, -9), Vector3(5.0, 22.0, 5.0), _wd(Color(0.82, 0.78, 0.7)))
	b.add("pyr", ch * Transform3D(Basis(Vector3.UP, PI * 0.25) * Basis.from_scale(Vector3(7.2, 10.0, 7.2)), Vector3(0, 27.0, -9)), _nw(Color(0.3, 0.32, 0.36)))
	for t in 3:
		var tx := Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(-330 + t * 190, 0, 250 + t * 20))
		b.cyl(tx, Vector3.ZERO, 1.8, 70.0, _nw(Color(0.86, 0.88, 0.9)))
		b.box(tx, Vector3(0, 69.0, 0), Vector3(3.0, 3.0, 8.0), _nw(Color(0.8, 0.82, 0.85)))
		for bl in 3:
			var bx := Transform3D(Basis(Vector3.RIGHT, bl * TAU / 3.0 + 0.5), Vector3(0, 70.5, -4.5))
			b.box(tx * bx, Vector3(0, 0, 0), Vector3(1.0, 30.0, 0.5), _nw(Color(0.88, 0.9, 0.92)))


# --- sand: desert town --------------------------------------------------------------------------

static func _desert_town(b: Arena3DBatch, rng: RandomNumberGenerator) -> void:
	var sand := Color(0.78, 0.64, 0.45)
	# Dunes and mesas first (furthest).
	for k in 16:
		var a := TAU * (k + rng.randf() * 0.6) / 16.0
		var pos := Vector3(cos(a) * 290.0, -1.5, sin(a) * 230.0)
		b.sphere(Transform3D(Basis(Vector3.UP, a), pos), Vector3.ZERO, Vector3(rng.randf_range(70, 140), rng.randf_range(10, 24), rng.randf_range(40, 70)), _nw(sand.lightened(rng.randf_range(0.05, 0.2))))
	for k in 6:
		var a := TAU * (k + rng.randf() * 0.7) / 6.0
		var xf := _at(a, 330.0, 260.0, rng, 0.5)
		var w := rng.randf_range(50.0, 80.0)
		for s in 3:
			b.box(xf, Vector3(0, s * 14.0, 0), Vector3(w * (1.0 - s * 0.22), 14.0, w * 0.55 * (1.0 - s * 0.2)), _nw(Color(0.72, 0.42, 0.28).lerp(Color(0.84, 0.58, 0.4), s * 0.3)))
	# Town: three rings of flat-roofed blocks.
	var pastel := [Color(0.88, 0.76, 0.62), Color(0.92, 0.84, 0.72), Color(0.7, 0.8, 0.82), Color(0.9, 0.66, 0.58), Color(0.95, 0.9, 0.8)]
	for ri in 3:
		var rx: float = [130.0, 175.0, 225.0][ri]
		var rz: float = [105.0, 140.0, 180.0][ri]
		var n: int = [44, 50, 54][ri]
		for k in n:
			var a := TAU * k / float(n) + rng.randf_range(-0.03, 0.03)
			var xf := _at(a, rx * rng.randf_range(0.97, 1.1), rz * rng.randf_range(0.97, 1.1), rng, 0.5)
			var w := rng.randf_range(10.0, 18.0)
			var h := rng.randf_range(8.0, 22.0) * (1.0 + 0.25 * ri)
			var c: Color = pastel[(k + ri) % pastel.size()]
			b.box(xf, Vector3.ZERO, Vector3(w, h, rng.randf_range(9.0, 14.0)), _wd(c))
			b.box(xf, Vector3(0, h, 0), Vector3(w + 0.8, 0.6, 10.0), _nw(c.lightened(0.18)))
			var pick := rng.randf()
			if pick < 0.18:        # dome
				b.sphere(xf, Vector3(0, h + 0.5, 0), Vector3(w * 0.34, w * 0.26, w * 0.34), _nw(Color(0.85, 0.82, 0.72)))
			elif pick < 0.3:       # minaret
				b.cyl(xf, Vector3(w * 0.5, 0, 0), 1.3, h + 12.0, _wd(c.lightened(0.1)))
				b.add("cone", xf * Transform3D(Basis.from_scale(Vector3(3.0, 4.0, 3.0)), Vector3(w * 0.5, h + 14.0, 0)), _nw(Color(0.3, 0.5, 0.5)))
			elif pick < 0.45:      # roof water tank
				for s in [-1.0, 1.0]:
					b.box(xf, Vector3(s * 1.4, h, 0), Vector3(0.3, 2.0, 0.3), _nw(Color(0.4, 0.4, 0.42)))
				b.cyl(xf, Vector3(0, h + 2.0, 0), 1.9, 2.4, _nw(Color(0.18, 0.2, 0.22)))
			if rng.randf() < 0.3:   # palm
				var po := Vector3(w * 0.5 + 3.0, 0, 5.0)
				b.cyl(xf, po, 0.45, 12.0, _nw(Color(0.4, 0.3, 0.2)))
				for lf in 5:
					var la := lf * TAU / 5.0
					var lx := Transform3D(Basis(Vector3.UP, la) * Basis(Vector3.RIGHT, 0.4), po + Vector3(0, 12.2, 0))
					b.box(xf * lx, Vector3(0, 0, -2.4), Vector3(1.2, 0.25, 5.0), _nw(Color(0.2, 0.42, 0.22)))
