extends SceneTree
## Venue (stands, hoardings, towers, crowd, skyline, signs) and the lighting / quality switch of Arena3D.
## Run: godot --headless --path . --script res://tests/venue_tests.gd

const SURFACES := ["asphalt", "concrete", "turf", "sand"]
var _fails := 0
var _passes := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	if ok:
		_passes += 1
	else:
		_fails += 1
		print("FAIL: ", msg)


func _inside_field(v: Vector3) -> bool:
	return absf(v.x) < ArenaMap.HALF.x - 0.001 and absf(v.z) < ArenaMap.HALF.y - 0.001 and v.y > 0.01


func _opts(surface: String, kind := "", level := 0, q := 0) -> Dictionary:
	var pm := ShaderMaterial.new()
	return {"surface": surface, "home": "BOS", "away": "MIA", "team_colors": [Color(0.2, 0.4, 0.9), Color(0.9, 0.3, 0.2)],
		"weather_kind": kind, "weather_level": level, "props_mat": pm, "haze": Color(0.7, 0.8, 0.9), "quality": q}


func _batch_verts(b: Arena3DBatch) -> PackedVector3Array:
	return b._v


func _run() -> void:
	var outer := Arena3DVenue.outer_half()
	_check(is_equal_approx(outer.x, 48.0 + 3.0 + 7 * 1.1) and is_equal_approx(outer.y, 30.0 + 3.0 + 7 * 1.1), "outer_half unchanged (cameras and venue_bounds rely on it)")
	for surf in SURFACES:
		var v := Arena3DVenue.new()
		var root := v.build(_opts(surf))
		# --- nothing of the venue lies inside the sim field
		var inside := 0
		var beyond := 0
		var hi := 0.0
		for arr in [v._solid._v, v._lamps._v, v._low._v, v._sv]:
			for p: Vector3 in arr:
				if _inside_field(p):
					inside += 1
				if absf(p.x) > outer.x + 10.0 or absf(p.z) > outer.y + 10.0:
					beyond += 1
				hi = maxf(hi, p.y)
		_check(inside == 0, "%s: %d venue vertices inside the field rectangle" % [surf, inside])
		_check(beyond == 0, "%s: %d venue vertices beyond stands + tower margin" % [surf, beyond])
		_check(hi < 45.0, "%s: venue height %.1f m" % [surf, hi])
		# --- skyline stays clear of the stands and towers
		var sky := Arena3DBatch.new()
		VenueSkyline.build(sky, surf)
		var near := 0
		for p: Vector3 in sky._v:
			if absf(p.x) < outer.x + 8.0 and absf(p.z) < outer.y + 8.0:
				near += 1
		_check(sky._v.size() > 1000 and near == 0, "%s: skyline built (%d verts) and %d vertices inside the stands + 8 m" % [surf, sky._v.size(), near])
		# --- crowd, signs, structure present
		_check(v._crowd["xf"].size() > 1500 and v._crowd["xf"].size() == v._crowd["shirt"].size() and v._crowd["xf"].size() == v._crowd["skin"].size(), "%s: crowd arrays line up (%d)" % [surf, v._crowd["xf"].size()])
		_check(v._sv.size() > 100 and v._sv.size() == v._suv.size() and v._sv.size() % 4 == 0, "%s: sign quads (%d)" % [surf, v._sv.size() / 4])
		for uv: Vector2 in v._suv:
			if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
				_check(false, "sign uv out of range")
				break
		_check(v.cones != null and v.crowd_high.size() == 2 and v.crowd_low.size() == 1, "%s: cones, two crowd multimeshes, one low band" % surf)
		# --- branding: signs in the home end outnumber the away end's; pools and halos exist
		var home_signs := 0
		var away_signs := 0
		for xf: Transform3D in v._sign_inst["xf"]:
			if xf.origin.x < -ArenaMap.HALF.x - 3.0:
				home_signs += 1
			elif xf.origin.x > ArenaMap.HALF.x + 3.0:
				away_signs += 1
		_check(home_signs > away_signs and away_signs > 0, "%s: home end holds more signs (%d) than the away end (%d)" % [surf, home_signs, away_signs])
		_check(v.crowd_signs != null and v.pools != null and v.halos != null, "%s: crowd signs, floodlight pools and halos built" % surf)
		# the floodlight pools lie just over the floor: the base quad at 0.06 m, its hot core 0.01 m above it so the two never z-fight
		for p: Vector3 in v.pools.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			if absf(p.y - 0.065) > 0.006 or absf(p.x) > outer.x + 10.0 or absf(p.z) > outer.y + 10.0:
				_check(false, "pool vertex off the floor or outside the venue")
				break
		v.set_quality(1)
		_check(not v.crowd_signs.visible and not v.halos.visible and v.pools.visible, "%s: LOW hides signs and halos, keeps the pools" % surf)
		root.free()
	# --- team colours reach the crowd and the signs: end stands are dominated by the team colour
	var v2 := Arena3DVenue.new()
	var r2 := v2.build(_opts("concrete"))
	var tcol := Color(0.2, 0.4, 0.9).srgb_to_linear()
	var ends := 0
	var team_hits := 0
	for i in v2._crowd["xf"].size():
		var xf: Transform3D = v2._crowd["xf"][i]
		if xf.origin.x < -ArenaMap.HALF.x - 3.0 and absf(xf.origin.z) < 25.0:
			ends += 1
			var c: Color = v2._crowd["shirt"][i]
			if absf(c.b - 0.9) < 0.2 and c.r < 0.6:
				team_hits += 1
	_check(ends > 200 and float(team_hits) / maxf(1.0, ends) > 0.5, "home end stand mostly wears the home colour (%d of %d)" % [team_hits, ends])
	_check(tcol.b > 0.0, "colour maths")
	r2.free()
	# --- signs atlas
	var tex := VenueSigns.build("BOS", "MIA", Color(0.2, 0.4, 0.9), Color(0.9, 0.3, 0.2))
	_check(tex.get_width() == VenueSigns.ATLAS.x and tex.get_height() == VenueSigns.ATLAS.y, "sign atlas size")
	var luv := VenueSigns.cell_uv(31)
	_check(luv.end.x <= 1.0 and luv.end.y <= 576.0 / 1536.0, "last hoarding cell is above the board row")
	var b1 := VenueSigns.board_uv(1)
	_check(b1.position.y >= 576.0 / 1536.0 and b1.end.x <= 1.0, "matchup board inside the atlas")
	# --- determinism
	var a := Arena3DVenue.new()
	var ra := a.build(_opts("turf"))
	var b := Arena3DVenue.new()
	var rb := b.build(_opts("turf"))
	_check(a._solid._v.size() == b._solid._v.size() and a._crowd["xf"].size() == b._crowd["xf"].size(), "venue is deterministic")
	ra.free()
	rb.free()
	# --- Arena3D: quality switch, all weathers, grade and sun
	var counts := {}
	for wx in [["clear", 0], ["rain", 2], ["snow", 2]]:
		var w := Weather.clear()
		if wx[0] != "clear":
			w.kind = Weather.RAIN if wx[0] == "rain" else Weather.SNOW
			w.level = wx[1]
			w.coverage = 0.4
			w._seed = 99
		var ar := Arena3D.build(ArenaMap.for_team("BOS"), w, {"away": "MIA", "quality": Arena3D.Quality.HIGH})
		root.add_child(ar)
		var venue: Arena3DVenue = ar._venue
		_check(venue != null and ar.sun != null and ar.sun.shadow_enabled, "%s: venue and shadowed sun in HIGH" % wx[0])
		_check(wx[0] != "clear" or ar.sun.light_color.r > ar.sun.light_color.b + 0.1, "%s: clear key light is warm" % wx[0])
		_check(ar._env.adjustment_enabled, "%s: colour grade on" % wx[0])
		_check(ar._vignette != null and ar._vignette.visible, "%s: vignette on in HIGH" % wx[0])
		var hi_nodes := 0
		for n in venue.crowd_high:
			_check(n.visible, "crowd visible in HIGH")
			hi_nodes += 1
		_check(venue.cones.visible and not venue.crowd_low[0].visible, "%s: HIGH shows cones and hides the low band" % wx[0])
		var hi_tris := 0
		for c in venue.root.get_children():
			hi_tris += _tris_of(c)
		ar.set_quality(Arena3D.Quality.LOW)
		_check(not ar.sun.shadow_enabled, "%s: no sun shadows in LOW" % wx[0])
		_check(not ar._vignette.visible, "%s: no vignette in LOW" % wx[0])
		_check(not venue.cones.visible and venue.crowd_low[0].visible, "%s: LOW hides cones, shows the band" % wx[0])
		for n in venue.crowd_high:
			_check(not n.visible, "high crowd hidden in LOW")
		# visible triangle estimate
		var lo_tris := 0
		for c in venue.root.get_children():
			if c.visible and c != venue.cones:
				lo_tris += _tris_of(c)
		var hi_vis := 0
		for c in venue.root.get_children():
			if c != venue.crowd_low[0]:
				hi_vis += _tris_of(c)
		counts[wx[0]] = [hi_vis, lo_tris]
		if wx[0] == "clear":
			for c in venue.root.get_children():
				print("  ", c.name, " tris ", _tris_of(c))
		_check(lo_tris < hi_vis, "%s: LOW draws fewer venue triangles (%d < %d)" % [wx[0], lo_tris, hi_vis])
		ar.set_quality(Arena3D.Quality.HIGH)
		_check(ar.sun.shadow_enabled and venue.crowd_high[0].visible and not venue.crowd_low[0].visible, "%s: switching back to HIGH restores everything" % wx[0])
		_check(hi_tris > 0 and hi_nodes == 2, "venue renders something")
		ar.free()
	print("venue triangles (HIGH visible / LOW visible): ", counts)
	print("venue tests: %d passed, %d failed" % [_passes, _fails])
	quit(1 if _fails > 0 else 0)


func _tris_of(c: Node) -> int:
	var t := 0
	if c is MeshInstance3D and c.mesh != null:
		for s in c.mesh.get_surface_count():
			t += (c.mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	elif c is MultiMeshInstance3D:
		var m := (c as MultiMeshInstance3D).multimesh
		t += (m.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3 * m.instance_count
	return t
