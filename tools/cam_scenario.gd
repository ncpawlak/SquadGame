## Scripted fake soldier movement shared by probe_camera.gd and shot_camera.gd (no engine dependency).
extends RefCounted

const DURATION := 62.0
const BOUNDS := Rect2(-48, -30, 96, 60)
const HILL := Vector2.ZERO

## Formation keyframes: [time, kind]. Soldiers 0-4 are team 0 (left), 5-9 team 1 (right).
const PHASES := [
	[0.0, "spawn"], [8.0, "spawn"], [16.0, "spread"], [24.0, "hill"], [36.0, "hill"],
	[42.0, "flank"], [48.0, "cluster"], [58.0, "cluster"],
]
## Soldier index -> time of death (they go alive=false).
const DEATHS := {7: 31.0, 2: 33.0, 8: 50.0, 5: 52.0, 9: 54.0}
## Scripted events: [time, kind, position].
const EVENTS := [[31.0, &"kill", Vector2(3, 2)], [33.0, &"kill", Vector2(-4, -3)], [34.0, &"kill", Vector2(5, 1)],
	[28.0, &"capture", Vector2(0, 0)], [50.0, &"kill", Vector2(20, -10)], [52.0, &"kill", Vector2(21, -9)],
	[56.0, &"capture", Vector2(0, 0)]]

static func formation(kind: String, i: int) -> Vector2:
	var team := 0 if i < 5 else 1
	var k := i % 5
	var sx := -1.0 if team == 0 else 1.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + i
	var jit := Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1))
	match kind:
		"spawn":
			return Vector2(sx * (38.0 + jit.x * 2), (k - 2) * 5.0 + jit.y)
		"spread":
			# wide: top and bottom flanks plus middle
			return Vector2(sx * (24.0 - k * 3.0) + jit.x * 3, [-26.0, -13.0, 0.0, 13.0, 26.0][k] + jit.y * 2)
		"hill":
			var a := TAU * (k / 5.0) + (0.0 if team == 0 else PI / 5.0)
			return Vector2(cos(a), sin(a)) * (7.0 + 3.0 * team) + Vector2(sx * 2.0, 0) + jit
		"flank":
			# one soldier sprints to the far corner, others hold the hill
			if i == 3:
				return Vector2(-44, 26)
			if i == 6:
				return Vector2(44, -26)
			return formation("hill", i) * 1.3
		"cluster":
			return Vector2(20, -10) + jit * 3.0 + Vector2(sx * 2.0, 0)
	return Vector2.ZERO

static func soldiers_at(t: float) -> Array:
	var out: Array = []
	var a := 0
	for n in PHASES.size() - 1:
		if t >= PHASES[n][0]:
			a = n
	var b := mini(a + 1, PHASES.size() - 1)
	var t0: float = PHASES[a][0]
	var t1: float = PHASES[b][0]
	var f := 0.0 if t1 <= t0 else clampf((t - t0) / (t1 - t0), 0.0, 1.0)
	f = f * f * (3.0 - 2.0 * f)
	for i in 10:
		var p: Vector2 = formation(PHASES[a][1], i).lerp(formation(PHASES[b][1], i), f)
		# small wobble so nothing is perfectly still
		p += Vector2(sin(t * 1.3 + i), cos(t * 1.1 + i * 2.0)) * 0.6
		var dead: bool = DEATHS.has(i) and t >= DEATHS[i]
		var in_fight := t >= 24.0 and t <= 36.0
		out.append({"id": i, "pos": p, "team": 0 if i < 5 else 1, "alive": not dead, "hp": 0.0 if dead else 1.0,
			"firing": in_fight and fmod(t * 2.0 + i, 3.0) < 1.0})
	return out

## Events whose time falls in (t0, t1], including a shot cadence during the hill fight.
static func events_between(t0: float, t1: float) -> Array:
	var out: Array = []
	for e in EVENTS:
		if e[0] > t0 and e[0] <= t1:
			out.append([e[1], e[2]])
	var s0 := int(floor(t0 * 4.0))
	var s1 := int(floor(t1 * 4.0))
	if s1 > s0:
		var ts := s1 / 4.0
		if ts >= 24.0 and ts <= 36.0:
			var sl := soldiers_at(ts)
			var sd: Dictionary = sl[s1 % 10]
			if sd.alive:
				out.append([&"shot", sd.pos])
	return out
