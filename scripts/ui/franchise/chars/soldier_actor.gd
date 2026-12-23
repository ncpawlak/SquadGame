## One soldier in the 3D viewer. Feed it a snapshot per engine tick with push_snapshot(); it interpolates, faces,
## picks an animation state and drives the model (placeholder or a pack). Engine coords (Vector2, metres) map to
## the floor plane: x -> x, y -> z.
##
## Snapshot (Dictionary, all keys optional except pos):
##   pos: Vector2          where he is after this tick
##   prev_pos: Vector2     where he was before it (default: pos)
##   hp: float             max_hp: float (default 100)
##   alive: bool           (default true)
##   posture: StringName   a MatchEngine.POSTURE_* value ("advancing", "bounding", "ducked", "peeking",
##                         "flanking", "falling back", "point")
##   reload_ticks: int     > 0 while reloading
##   reload_secs: float    how long this reload takes (his Reload rating's); absent: reload_ticks engine ticks when it
##                         starts. The reload clip is played over it.
##   firing: bool          fired this tick
##   target_pos: Vector2   what he shoots at; Vector2.INF or absent = none
##   hit_recently: bool    took damage recently (flinch on the rising edge)
##   suppressed: bool      fire is keeping his head down (a small flinch on the rising edge)
##   called: bool          the enemy squad has called him as its target (a faint pulsing mark on the floor)
##   ground: StringName    &"rain" / &"snow" while he stands in a slowing weather patch, else &""
##   ground_depth: float   how deep the patch is there (0..1)
##   threat_pos: Vector2   where he last saw the enemy (faced while ducked and no target)
##   aim_pos: Vector2      what he keeps his rifle on while engaged (a visible target, else a recent threat);
##                         Vector2.INF = not engaged. Absent: the target (if any) is used. While engaged he faces it
##                         whatever way he moves (backpedal, strafe, diagonals); not engaged he faces his travel.
##   cover_rect: Rect2     the prop he hides behind (absent = none), with cover_h its height in metres: a low cover is
##                         peeked over (pop up and duck), a tall one is leaned round (the side comes from the geometry)
##   aim_pitch: float      radians his rifle points up (+) or down (-) (player mode); the spine bends to it
##   aim_point: Vector3    the world point he aims at (player mode: the crosshair's); his rifle is turned onto it while
##                         engaged. Vector3.INF or absent = none
##   target_point: Vector3 the world point his shot lands (player mode); his tracers end there. Absent: near target_pos
## A kill is announced separately with notify_kill() just before the snapshot that has alive = false.
class_name SoldierActor
extends Node3D

const ENGINE_TICK := 0.5
const HIT_TIME := 0.35
const SPAWN_TIME := 0.4
const RUN_SPEED_MIN := 0.4      # m/s below which he counts as standing
const RUN_SPEED := 3.0          # jog from here (below: walk); live soldiers walk 1.6 to 2.8 m/s, sprint 4.2 to 8
const SPRINT_SPEED := 5.0       # sprint from here, or from RUSH_SPEED when the posture says he is rushing
const RUSH_SPEED := 4.0
const LOW_COVER := 1.4
## Detail by camera distance (metres), with hysteresis so a soldier on a threshold never flickers: HERO up close (and for the
## followed soldier), GAME on the field, LOW far away. Low quality is always LOW.
const HERO_NEAR := 17.0
const HERO_FAR := 21.0
const HERO_FOLLOW := 45.0       # the followed soldier stays HERO out to here
const LOW_FAR := 95.0
const LOW_BACK := 80.0
## The soldier model every actor starts with: the v2 soldier is the game's soldier. Set this to false to fall back to the
## placeholder model, which stays in the repo (or call set_model() with it for one actor). A constant on purpose: a static
## variable here crashed the engine at exit.
const USE_V2 := true          # cover up to this high is peeked over
## Every actor starts with the imported Meshy glTF soldier (GltfSoldierModel) on the base body, wearing his player's 3D
## look (set_look_soldier). Takes precedence over USE_V2; set false to go back to the procedural soldier.
const USE_GLTF := true
## Soldiers are drawn this much bigger than life so teams read at broadcast distance. The model, its muzzle (tracer
## and flash origin), the nameplate height and the shot target height all scale together.
const BODY_SCALE := 1.25
const CHEST := 1.15 * BODY_SCALE
## The player's rules for an AI soldier's live rounds (PilotFire, see aim_shot / can_fire): a round he fires squares him up
## to its point at once and keeps his body and rifle on it SHOT_HOLD s.
const SHOT_HOLD := 0.6

var callsign := "":
	set(v):
		callsign = v
		if _label:
			_label.text = v
var team_color := Color.WHITE
## Seconds of viewer time per engine tick: 0.5 / viewer speed. Set with set_playback_speed().
var tick_seconds := ENGINE_TICK
## Player mode (PilotMode): >= 0 means a person drives him. The controller sets his position every frame; this is his speed
## (m/s, picks the gait) and drive_move his travel direction (world space, picks the direction-aware gait).
var drive_speed := -1.0
var drive_move := Vector3.ZERO
## Set by a controller playing a one-off clip on his model (PilotBody.play_override): the state machine leaves it alone.
var held_clip := &""
## Set true by a controller that draws his rounds itself (PLAY's live fire, PilotFire: a tracer per real round): the
## cosmetic tracers of `firing` stop; the firing pose stays.
var external_fire := false
var _driven_from := Vector3.ZERO
## Set true by the viewer for a goal / round / match win; overrides everything but death and hit.
var celebrating := false
## Splash / snow-kick particles at the feet in a weather patch. The viewer turns this off on the Low quality tier.
var ground_fx := true
## Physics ragdoll on death (High tier only; the viewer follows its quality switch). Low uses the authored fall.
var ragdoll_fx := true
## Prop footprints the ragdoll collides with, from SoldierRagdoll.pack_props() (shared between the actors; empty = floor only).
var ragdoll_props: Array = []
## Uniform style: camouflage (true) or solid kit. Set with set_camo().
var camo := false
## Detail level the model is on while High quality (0 HERO, 1 GAME, 2 LOW), see update_lod().
var _lod := 1
## Health: a thin bar under the callsign (green, amber under half, red under DIM_BELOW). Shown only while show_health is on
## (the viewer turns it on in PLAY, never while watching).
const DIM_BELOW := 0.25
const BAR_W := 0.9
const BAR_H := 0.07
const STAMINA_SHADER := preload("res://assets/shaders/stamina_bar.gdshader")
var stamina := 1.0:
	set(v):
		v = clampf(v, 0.0, 1.0)
		if is_equal_approx(v, stamina):
			return
		stamina = v
var show_health := false:
	set(v):
		if v == show_health:
			return
		show_health = v
		if _bar:
			_bar.visible = v
		_apply_bar()
var show_nameplate := true:
	set(v):
		show_nameplate = v
		if _plate:
			_plate.visible = v

var model: SoldierModel
var _reload_secs := 0.0   # the reload the model's clip is timed to (0: none)
var _trim_color := Color.WHITE
var _base_color := Color(0, 0, 0, 0)   # base layer; alpha 0 = none given (the model derives one from the main colour)
var _skin := Color(0, 0, 0, 0)         # skin tone; alpha 0 = none given (the model keeps its own)
var fx := ShotFx.new()
var state: StringName = SoldierModel.IDLE   # current animation state (read-only for callers)

var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _elapsed := 0.0
var _snap: Dictionary = {}
var _alive := true
var _hit_left := 0.0
var _hit_head := false
var _was_suppressed := false
var _mark: MeshInstance3D
var _mark_mat: StandardMaterial3D
var _mark_on := false
var _mark_t := 0.0
var _was_hit := false
var _spawn_left := 0.0
var _yaw := 0.0
var _speed := 0.0
var _fire_left := 0.0
var _target: Variant = null
var _plate: Node3D
var _ground: StringName = &""
var _ground_depth := 0.0
var _threat: Variant = null
var _cover_rect := Rect2()
var _cover_h := -1.0
var _lean_default := 1.0
var _kill_from := Vector2.INF
var _kill_head := false
var _kill_region := &""
var _just_died := false
var _death := {}        # how his current death began ({dir, head, region}), so a restored scene lays him down the same way
var _settle := false    # the next frame jumps straight to the current pose (restore_snapshot)
var _aim_at: Variant = null       # engaged: where the rifle points, whatever the legs do
var _aiming := false              # facing the aim point this frame (false: facing travel)
var _fleeing := false             # engaged but running away fast with no shot to take: turned to his travel
var _since_shot := 9.0
var _since_sprint := 9.0          # seconds since he last played the sprint (the player's sprint-to-fire delay)
var _shot_point := Vector3.INF    # the point his last live round went at (aim_shot), held _shot_left s
var _shot_left := 0.0
var _kick: GPUParticles3D
var _kick_kind: StringName = &""
var _label: Label3D
var _bar: MeshInstance3D
var _bar_mat: ShaderMaterial
const RING_SHADER := preload("res://scripts/ui/franchise/chars/ground_ring.gdshader")
const RING_SIZE := 2.85         # metres across at ring_scale 1 (1.5x the first version)
const RING_DRAIN := 0.9         # trailing HP drain, fraction of full HP per second
## Ground ring (see ground_ring.gdshader): the viewer sets the screen-up direction, a distance-based scale and the
## followed soldier's emphasis.
var ring_scale := 1.0
## Off for the soldier a player-mode camera sits behind (his ring would fill the bottom of the screen).
var show_ring := true
var emphasised := false
var _ring: MeshInstance3D
var _ring_mat: ShaderMaterial
var _hp := 1.0
var _hp_trail := 1.0
var _ring_alpha := 1.0

func _init() -> void:
	_lean_default = 1.0 if (get_instance_id() & 1) == 0 else -1.0
	add_child(fx)
	_build_nameplate()
	_build_ring()
	if USE_GLTF:
		var was := GltfSoldierModel.base_body
		GltfSoldierModel.base_body = true
		set_model(GltfSoldierModel.new())
		GltfSoldierModel.base_body = was
	else:
		set_model(SoldierV2Model.create(SoldierV2Parts.GAME) if USE_V2 else PlaceholderSoldierModel.new())

func set_playback_speed(speed: float) -> void:
	tick_seconds = ENGINE_TICK / maxf(speed, 0.1)

func set_team_color(c: Color) -> void:
	team_color = c
	if model:
		model.set_team_color(c)
	if _label:
		_label.modulate = c.lightened(0.5)

## Two-colour outfit: `main` kit and `trim` accent. The main colour also tints the nameplate, muzzle flash and tracers.
func set_outfit(main: Color, trim: Color, base := Color(0, 0, 0, 0)) -> void:
	team_color = main
	_trim_color = trim
	_base_color = base
	if model:
		model.set_outfit(main, trim, base)
	if _label:
		_label.modulate = main.lightened(0.5)
	if _ring_mat:
		_ring_mat.set_shader_parameter("kit", main)
	fx.set_tint(main)

## The model seam: replace the placeholder with any SoldierModel (e.g. a pack-backed one). Frees the old one.
func set_model(m: SoldierModel) -> void:
	if model:
		remove_child(model)
		model.queue_free()
	model = m
	add_child(model)
	model.set_outfit(team_color, _trim_color, _base_color)
	model.set_camo(camo)
	if _skin.a > 0.0:
		model.set_skin(_skin)
	model.set_base_detail(_lod)
	_apply_look3d()
	_apply_action_ratings()
	if _plate:
		_plate.position.y = model.head_height() * BODY_SCALE + 0.45

func set_camo(on: bool) -> void:
	camo = on
	if model:
		model.set_camo(on)

## The player's skin tone (Look.SKIN), for models that show skin.
func set_skin(c: Color) -> void:
	_skin = c
	if model:
		model.set_skin(c)


## The player whose 3D look (SoldierLook3D: outfit, head, facial hair) a base-body GltfSoldierModel wears.
func set_look_soldier(s: Soldier) -> void:
	_look_soldier = s
	_apply_look3d()
	if s != null:
		set_action_ratings(s.effective_stats())


## His ratings in his body language: Toughness shortens his flinch when hit (`flinch`), Agility quickens his getting down
## and up (meta quickness on his model). 50 is the clips as authored.
func set_action_ratings(st: Dictionary) -> void:
	flinch = lerpf(1.4, 0.6, FpsRatings.norm(st, Stats.TOUGHNESS))
	_quickness = lerpf(0.75, 1.25, FpsRatings.norm(st, Stats.AGILITY))
	_apply_action_ratings()


func _apply_action_ratings() -> void:
	if model != null:
		model.set_meta(&"quickness", _quickness)
		model.set_meta(&"hit_pace", flinch)


## How long his flinch lasts over HIT_TIME (his Toughness; set_action_ratings).
var flinch := 1.0
var _quickness := 1.0


var _look_soldier: Soldier
## Standby for the pregame line-up and postgame (GltfSoldierModel.set_standby): while he stands idle a GltfSoldierModel
## breathes and fidgets with empty hands (UNARMED) or holds rifle_idle (ARMED) instead of the match idle or aim; moving,
## firing or any other state hands him back to the match clips. Other models ignore it.
var standby := GltfSoldierModel.Standby.OFF
## A CombineNpcDirector picks his clips (CombineNpcDirector.attach sets it): the actor leaves the model's clip alone.
var directed := false

func _apply_look3d() -> void:
	var g := model as GltfSoldierModel
	if g == null or not g.is_base_body() or _look_soldier == null:
		return
	g.set_loadout(SoldierLook3D.loadout_for(_look_soldier))
	g.set_hair(SoldierLook3D.hair_for(_look_soldier))


## Picks the model's detail level from the camera: HERO within HERO_NEAR (out to HERO_FAR once there, and for the followed
## soldier), LOW beyond LOW_FAR (back to GAME under LOW_BACK), GAME between. `force` >= 0 fixes the level (intro, podium).
## Only the meshes change (same skeleton), so pose and animation carry straight over.
func update_lod(cam_pos: Vector3, force := -1) -> void:
	var want := _lod
	if force >= 0:
		want = force
	else:
		var d := global_position.distance_to(cam_pos)
		match _lod:
			0:
				want = 1 if d > (HERO_FOLLOW if emphasised else HERO_FAR) else 0
			1:
				want = 0 if d < HERO_NEAR or (emphasised and d < HERO_FOLLOW - 5.0) else (2 if d > LOW_FAR else 1)
			_:
				want = 1 if d < LOW_BACK else 2
	if want != _lod:
		_lod = want
		if model:
			model.set_base_detail(_lod)


## The killing shot: where the shooter stood, whether it was a headshot and (when known) the HitRegions region it hit.
## Call before the snapshot that has alive = false; the fall (away from the shooter: backward from the front, forward
## from behind, sideways from the flank; by region and posture, CombatReactions.death_clip) follows it. A region, once
## given, holds until the death begins (a later call without one, e.g. the sim's kill event, keeps it).
func notify_kill(killer_pos: Vector2, headshot := false, region := &"") -> void:
	_kill_from = killer_pos
	_kill_head = headshot or region == HitRegions.HEAD
	if region != &"":
		_kill_region = region


## A non-lethal headshot (the sim's "shot" event with result HEADSHOT): flinch now, and models with a head-hit
## reaction play it (the "head_hit" hint) for the rest of this HIT; the head snaps along `dir` (the round's travel,
## world; ZERO: from the front) over it, crouched too.
func notify_headshot(dir := Vector3.ZERO) -> void:
	if not _alive:
		return
	_hit_left = HIT_TIME * flinch
	_hit_head = true
	_flinch(HitRegions.HEAD, dir, "", true)


## A hit landed now (PLAY's live fire, between engine ticks): the bone it hit (`bone`, else the region's) kicks along
## `dir` (the round's travel, world; ZERO: from the front), and a `big` one plays the hit clip too.
func notify_hit(region := &"", dir := Vector3.ZERO, big := true, bone := "") -> void:
	if not _alive:
		return
	if big:
		_hit_left = HIT_TIME * flinch
	if region != &"":
		_flinch(region, dir, bone, big)


func _flinch(region: StringName, dir: Vector3, bone: String, big: bool) -> void:
	if model == null:
		return
	var d := dir if dir.length_squared() > 1e-6 else global_basis.z   # he faces -Z: a round from the front travels +Z
	model.flinch(CombatReactions.flinch_bone(region, bone), d, CombatReactions.KICK_BIG if big else CombatReactions.KICK_SMALL)


## Teleport (spawn, round reset) without interpolating.
func snap_to(p: Vector2, facing := Vector2.ZERO) -> void:
	_from = Vector3(p.x, 0, p.y)
	_to = _from
	position = _from
	_elapsed = tick_seconds
	_shot_left = 0.0
	if facing.length_squared() > 0.01:   # a new round: on his spawn facing the field
		_yaw = atan2(-facing.x, -facing.y)
		rotation.y = _yaw


## Driven playback (the replay): the model's clips only advance in _process(delta), on the caller's clock.
func set_driven(on: bool) -> void:
	if model:
		model.set_driven(on)


## How his current death began ({dir: Vector2 bullet travel in his frame, head: bool, region: StringName}); empty while alive.
func death_info() -> Dictionary:
	return _death.duplicate()


## Puts him back in the state of snapshot `s` without any of its transitions: no spawn pop, no flinch, no fall. A dead
## soldier lies in the final pose of the death `death` (death_info()) describes. The replay uses this to set up its first
## frame and the viewer to hand the live match back afterwards.
func restore_snapshot(s: Dictionary, death := {}) -> void:
	_alive = bool(s.get("alive", true))
	_was_hit = bool(s.get("hit_recently", false))
	_was_suppressed = bool(s.get("suppressed", false))
	var q := s.duplicate()
	q["prev_pos"] = s.get("pos", Vector2.ZERO)
	push_snapshot(q)
	snap_to(s.get("pos", Vector2.ZERO))
	_just_died = false
	_spawn_left = 0.0
	_hit_left = 0.0
	_hit_head = false
	_speed = 0.0
	_hp_trail = _hp
	_kill_from = Vector2.INF
	_kill_head = false
	_kill_region = &""
	_death = {}
	_settle = true
	if not _alive and model:
		_death = {"dir": death.get("dir", Vector2(0, 1)), "head": bool(death.get("head", false)),
			"region": StringName(death.get("region", &""))}
		model.begin_death(_death["dir"], _death["head"], false, _death["region"])


## The reload clip runs as long as his reload does (snapshot reload_secs, else the engine ticks it starts with).
func _sync_reload(s: Dictionary) -> void:
	var ticks := int(s.get("reload_ticks", 0))
	var secs := float(s.get("reload_secs", 0.0)) if ticks > 0 else 0.0
	if ticks > 0 and secs <= 0.0:
		secs = _reload_secs if _reload_secs > 0.0 else ticks * MatchEngine.TICK_SECONDS
	if is_equal_approx(secs, _reload_secs):
		return
	_reload_secs = secs
	var ap: AnimationPlayer = (model as GltfSoldierModel).animation_player() if model is GltfSoldierModel else null
	var len := ap.get_animation(&"reload").length if ap != null and ap.has_animation(&"reload") else 0.0
	if len > 0.0:   # the model plays the reload clip at meta reload_rate
		model.set_meta(&"reload_rate", len / secs if secs > 0.0 else 1.0)


func push_snapshot(s: Dictionary) -> void:
	var was_alive := _alive
	_snap = s
	_sync_reload(s)
	_alive = bool(s.get("alive", true))
	var p: Vector2 = s.get("pos", Vector2.ZERO)
	var pp: Vector2 = s.get("prev_pos", p)
	_to = Vector3(p.x, 0, p.y)
	_from = Vector3(pp.x, 0, pp.y)
	if _from.distance_to(_to) > 8.0:     # respawn / teleport, don't slide across the map
		_from = _to
	_elapsed = 0.0
	var t: Variant = s.get("target_pos", Vector2.INF)
	if t is Vector2 and (t as Vector2).x < INF:
		_target = Vector3(t.x, 0, t.y)
	else:
		_target = null
	var av: Variant = s.get("aim_pos", null)
	if av is Vector2:
		_aim_at = Vector3((av as Vector2).x, 0, (av as Vector2).y) if (av as Vector2).x < INF else null
	else:
		_aim_at = _target   # older callers: the target is what he aims at
	var tv: Variant = s.get("threat_pos", Vector2.INF)
	if tv is Vector2 and (tv as Vector2).x < INF:
		_threat = Vector3((tv as Vector2).x, 0, (tv as Vector2).y)
	else:
		_threat = null
	var cr: Variant = s.get("cover_rect", null)
	if cr is Rect2:
		_cover_rect = cr
		_cover_h = float(s.get("cover_h", 1.2))
	else:
		_cover_h = -1.0
	if was_alive and not _alive:
		_just_died = true
	_ground = s.get("ground", &"")
	_ground_depth = float(s.get("ground_depth", 1.0))
	var hit := bool(s.get("hit_recently", false))
	if hit and not _was_hit and _alive:
		_hit_left = HIT_TIME * flinch
	_was_hit = hit
	var sup := bool(s.get("suppressed", false))
	if sup and not _was_suppressed and _alive and _hit_left <= 0.0:
		_hit_left = HIT_TIME * flinch * 0.6
	_was_suppressed = sup
	_mark_on = _alive and bool(s.get("called", false))
	if _alive and not was_alive:
		_spawn_left = SPAWN_TIME
		_death = {}
	var hp_frac := clampf(float(s.get("hp", 100.0)) / maxf(float(s.get("max_hp", 100.0)), 1.0), 0.0, 1.0)
	if _alive and not was_alive:
		_hp_trail = hp_frac   # respawn: no drain trail
	_hp = hp_frac
	if show_health:
		_apply_bar()

func _process(delta: float) -> void:
	_elapsed += delta
	var t := clampf(_elapsed / maxf(tick_seconds, 0.01), 0.0, 1.0)
	var prev := _driven_from if drive_speed >= 0.0 else position
	if drive_speed >= 0.0:   # player mode: the controller placed him this frame
		_driven_from = position
		t = 0.0
	else:
		position = _from.lerp(_to, t)
	var moved := position - prev
	var inst := moved.length() / maxf(delta, 0.0001)
	_speed = drive_speed if drive_speed >= 0.0 else lerpf(_speed, inst if t < 1.0 else 0.0, 1.0 - exp(-14.0 * delta))
	_hit_left = maxf(_hit_left - delta, 0.0)
	if _hit_left <= 0.0:
		_hit_head = false
	_update_ground()
	_update_ring(delta)
	_update_mark(delta)
	_spawn_left = maxf(_spawn_left - delta, 0.0)
	var firing := _alive and bool(_snap.get("firing", false)) and t < 1.0
	_since_shot = 0.0 if firing else _since_shot + delta
	_shot_left = maxf(_shot_left - delta, 0.0) if _alive else 0.0
	var sight: Variant = _sight()
	_update_aiming(sight)
	state = _resolve_state()
	_since_sprint = 0.0 if state == SoldierModel.SPRINT else _since_sprint + delta
	_face(delta, moved, sight)
	var blend := 0.08 if state == SoldierModel.HIT else (0.12 if state == SoldierModel.DEATH else 0.2)
	if _settle:
		blend = 0.0
	if _just_died:
		_just_died = false
		_death = {"dir": _death_direction(), "head": _kill_head, "region": _kill_region}
		model.begin_death(_death["dir"], _kill_head, ragdoll_fx, _kill_region)
		_kill_from = Vector2.INF
		_kill_head = false
		_kill_region = &""
	model.set_hint(_hint(sight))
	var g := model as GltfSoldierModel
	if held_clip != &"" and _alive:
		pass   # the controller's clip plays on
	elif directed:
		pass
	elif g != null and standby != GltfSoldierModel.Standby.OFF and state in [SoldierModel.IDLE, SoldierModel.AIM] and not firing:
		if g.standby() != standby:
			g.set_standby(standby)
	else:
		model.set_state(state, firing, _speed, blend)
		if _settle and state == SoldierModel.DEATH:
			model.settle_death()
	_settle = false
	model.advance(delta)
	var pop := 1.0
	if _spawn_left > 0.0:
		pop = 1.0 + 0.25 * sin(PI * _spawn_left / SPAWN_TIME)
	model.scale = Vector3.ONE * pop * BODY_SCALE
	_do_fire(delta, firing)

## Weather patch cue: the model's heavy stride and wet / snowy legs, and splashes or snow kicked up at the feet.
func _update_ground() -> void:
	var on := _ground != &"" and _alive
	model.set_ground(_ground if on else &"", _ground_depth)
	var kick := on and ground_fx and _speed > 0.8
	if kick and (_kick == null or _kick_kind != _ground):
		_make_kick()
	if _kick != null:
		_kick.emitting = kick

func _make_kick() -> void:
	if _kick != null:
		_kick.queue_free()
	_kick_kind = _ground
	var snow := _ground == &"snow"
	_kick = GPUParticles3D.new()
	_kick.amount = 20
	_kick.lifetime = 0.55
	_kick.local_coords = false   # drops stay where they were kicked up
	_kick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 55.0
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 2.6 if not snow else 1.6
	pm.gravity = Vector3(0, -9.0 if not snow else -3.5, 0)
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.22
	pm.scale_min = 0.6
	pm.scale_max = 1.4
	_kick.process_material = pm
	var mesh := SphereMesh.new()
	mesh.radius = 0.06 if not snow else 0.075
	mesh.height = mesh.radius * 2.0
	mesh.radial_segments = 6
	mesh.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.72, 0.86, 1.0, 0.9) if not snow else Color(0.97, 0.98, 1.0)
	mesh.material = mat
	_kick.draw_pass_1 = mesh
	_kick.position.y = 0.08
	add_child(_kick)

func _resolve_state() -> StringName:
	if not _alive:
		return SoldierModel.DEATH
	if _hit_left > 0.0:
		return SoldierModel.HIT
	if celebrating:
		return SoldierModel.CELEBRATE
	if int(_snap.get("reload_ticks", 0)) > 0:
		return SoldierModel.RELOAD
	var posture: StringName = _snap.get("posture", &"advancing")
	if posture == &"ducked":
		return SoldierModel.CROUCH
	if posture == &"peeking":
		return SoldierModel.PEEK
	if bool(_snap.get("sprinting", false)) and _speed > RUN_SPEED_MIN:
		return SoldierModel.SPRINT if _speed >= RUSH_SPEED else SoldierModel.RUN   # the player's sprint (a slow one jogs)
	if _speed > RUN_SPEED_MIN:
		var g := _gait(posture)
		return SoldierModel.RUN if (g == SoldierModel.SPRINT and _aiming) else g   # no sprinting with the rifle up
	if bool(_snap.get("firing", false)) or _aiming:
		return SoldierModel.AIM
	return SoldierModel.IDLE

## Walk, jog or sprint by ground speed (from the position delta); a soldier bounding, flanking or falling back is rushing.
func _gait(posture: StringName) -> StringName:
	var rushing := posture == &"bounding" or posture == &"flanking" or posture == &"falling back"
	if _speed >= SPRINT_SPEED or (rushing and _speed >= RUSH_SPEED):
		return SoldierModel.SPRINT
	if _speed >= RUN_SPEED or (rushing and _speed >= 2.0):
		return SoldierModel.RUN
	return SoldierModel.WALK


## Direction the killing bullet travelled, in the model's frame (x right, y back); a front hit is (0, 1).
func _death_direction() -> Vector2:
	if _kill_from.x >= INF:
		return Vector2(0, 1)
	var w := Vector3(position.x - _kill_from.x, 0, position.z - _kill_from.y)
	if w.length() < 0.05:
		return Vector2(0, 1)
	var l := Basis(Vector3.UP, -_yaw) * w.normalized()
	return Vector2(l.x, l.z)


## Per-frame context for the model: which way he leans out round cover (and whether it is a low cover he pops over),
## his velocity in his own frame (strafing, backpedalling) and where the target is relative to him (the scope follows it).
func _hint(sight: Variant) -> Dictionary:
	var h := {}
	var b := Basis(Vector3.UP, _yaw)
	if _cover_h > 0.0:
		h["over"] = _cover_h <= LOW_COVER
		var side := _lean_default
		if sight != null:
			var fwd := ((sight as Vector3) - position)
			fwd.y = 0.0
			if fwd.length() > 0.1:
				var right := fwd.normalized().cross(Vector3.UP)    # his right when facing the sight line
				var lat := (Vector3(_cover_rect.get_center().x, 0, _cover_rect.get_center().y) - position).dot(right)
				if absf(lat) > 0.2:
					side = -signf(lat)   # lean toward the open side of the cover
		h["lean_side"] = side
	else:
		h["over"] = false
	var mv := drive_move if drive_speed >= 0.0 else _to - _from
	if _speed > RUN_SPEED_MIN and mv.length() > 0.01:
		var l := b.inverse() * mv.normalized()
		h["move"] = Vector2(l.x, l.z)
	h["engaged"] = _aiming
	h["head_hit"] = _hit_head and _hit_left > 0.0
	h["limp"] = _alive and bool(_snap.get("limp", false))
	h["crouched"] = _snap.get("posture", &"") == &"ducked"
	h["sprint"] = state == SoldierModel.SPRINT and bool(_snap.get("sprinting", false))
	h["look"] = _look(sight)
	if sight != null and _aiming:
		var chest := Vector3((sight as Vector3).x, CHEST, (sight as Vector3).z) - (position + Vector3(0, CHEST * 0.9, 0))
		h["aim"] = b.inverse() * chest
	h["pitch"] = float(_snap.get("aim_pitch", 0.0)) if _alive else 0.0
	var ap: Variant = _snap.get("aim_point", Vector3.INF)
	if not _snap.has("aim_point") and sight != null and _alive and _aiming:   # AI: rifle on his shot, else the chest
		ap = _shot_point if _shot_left > 0.0 else Vector3((sight as Vector3).x, CHEST, (sight as Vector3).z)
		var to: Vector3 = ap - (position + Vector3(0, CHEST, 0))
		h["pitch"] = atan2(to.y, Vector2(to.x, to.z).length())
	h["aim_point"] = ap if ap is Vector3 and _alive and _aiming else Vector3.INF
	return h


## Where his head turns, relative to his body (radians, + to his left): the player's view (look_yaw) while his body runs
## another way, or a soldier running from the sight he is not aiming at looking back at it. The model clamps it.
func _look(sight: Variant) -> float:
	if not _alive:
		return 0.0
	var lv: Variant = _snap.get("look_yaw", null)
	if lv is float:
		return angle_difference(_yaw, lv)
	if sight != null and not _aiming:
		var to := (sight as Vector3) - position
		if Vector2(to.x, to.z).length() > 0.5:
			return angle_difference(_yaw, atan2(-to.x, -to.z))
	return 0.0


## What he is looking at: the engaged aim point, or (ducked / peeking) the last known threat.
func _sight() -> Variant:
	if not _alive:
		return null
	if _shot_left > 0.0:
		return _shot_point
	if _aim_at != null:
		return _aim_at
	var posture: StringName = _snap.get("posture", &"advancing")
	if _threat != null and (posture == &"ducked" or posture == &"peeking"):
		return _threat
	return null


## Decides whether the weapon leads (face the aim point, legs go wherever the sim sends them) or the travel does. Engaged,
## he always aims, backpedalling, strafing or running toward it, unless he is running away fast from an enemy behind him
## with no shot to take (then he turns and runs); the moment he fires again he turns back and shoots.
func _update_aiming(sight: Variant) -> void:
	_aiming = false
	if _shot_left > 0.0 and _alive:   # a live round just went: he faces it, rifle up, whatever his legs do
		_fleeing = false
		_aiming = true
		return
	if sight == null or bool(_snap.get("sprinting", false)):
		_fleeing = false
		return
	var posture: StringName = _snap.get("posture", &"advancing")
	var travel := _to - _from
	travel.y = 0.0
	if posture == &"ducked" or posture == &"peeking" or _speed <= RUN_SPEED_MIN or travel.length() < 0.01:
		_fleeing = false
		_aiming = true
		return
	var to_sight := (sight as Vector3) - position
	to_sight.y = 0.0
	var ang := absf(angle_difference(atan2(-travel.x, -travel.z), atan2(-to_sight.x, -to_sight.z)))
	if _fleeing:
		if ang < 1.4 or _since_shot < 0.25:
			_fleeing = false
	elif ang > 1.9 and _speed >= RUSH_SPEED and _since_shot > 0.8:
		_fleeing = true
	_aiming = not _fleeing


func _face(delta: float, moved: Vector3, sight: Variant) -> void:
	if not _alive:
		rotation.y = _yaw
		return
	var dir := Vector3.ZERO
	if _aiming and sight != null:
		dir = (sight as Vector3) - position
	elif moved.length() > 0.0005 and _speed > RUN_SPEED_MIN:
		# Direction of this tick's whole move, not the per-frame step: a frame step is tiny at high fps or low
		# speed and fell under the 0.05 m turn threshold below, leaving the soldier stuck facing his old heading.
		dir = _to - _from if _to.distance_to(_from) > 0.05 else moved
		if drive_speed >= 0.0 and drive_move.length() > 0.05:
			dir = drive_move   # player mode: the controller's velocity
	elif sight != null:
		dir = (sight as Vector3) - position
	dir.y = 0.0
	if dir.length() > 0.05:
		var want := atan2(-dir.x, -dir.z)
		_yaw = want if _settle else lerp_angle(_yaw, want, 1.0 - exp(-10.0 * delta))
	rotation.y = _yaw


## Live fire (PilotFire), the player's rule: no round while he sprints, nor within PilotBody.fire_delay of a sprint's end.
## `agility` is his normalised Agility (0..1).
func can_fire(agility := 0.5) -> bool:
	return _alive and state != SoldierModel.SPRINT and _since_sprint >= PilotBody.fire_delay(agility)


## Live fire (PilotFire): he looses (or, `snap` false, is about to loose) a round at world point `at`. Like the player, his
## rifle points where he shoots: he squares up to it at once (`snap`) and his rifle is turned onto it for SHOT_HOLD s.
func aim_shot(at: Vector3, snap := true) -> void:
	if not _alive:
		return
	_shot_point = at
	_shot_left = SHOT_HOLD
	_fleeing = false
	_aiming = true
	var to := at - position
	if snap and Vector2(to.x, to.z).length() > 0.3:
		_yaw = atan2(-to.x, -to.z)
		rotation.y = _yaw

func _do_fire(delta: float, firing: bool) -> void:
	if not firing or external_fire:
		_fire_left = 0.0
		return
	_fire_left -= delta
	if _fire_left <= 0.0:
		_fire_left = clampf(tick_seconds * 0.3, 0.05, 0.2)
		var end: Variant = null
		var tp3: Variant = _snap.get("target_point", Vector3.INF)
		if tp3 is Vector3 and (tp3 as Vector3).x < INF:
			end = tp3
		elif _target != null:
			var tp: Vector3 = _target
			end = Vector3(tp.x, CHEST, tp.z) + Vector3(randf_range(-0.3, 0.3), randf_range(-0.2, 0.2), randf_range(-0.3, 0.3))
		fx.fire(model.get_muzzle(), end)
		model.kick()

func _build_nameplate() -> void:
	_plate = Node3D.new()
	_plate.position.y = 2.3
	add_child(_plate)
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.pixel_size = 0.006
	_label.font_size = 40
	_label.outline_size = 12
	_label.outline_modulate = Color(0, 0, 0, 0.9)
	_label.position.y = 0.16
	_label.text = callsign
	_plate.add_child(_label)
	_bar = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(BAR_W, BAR_H)
	_bar.mesh = qm
	_bar_mat = ShaderMaterial.new()
	_bar_mat.shader = STAMINA_SHADER
	_bar.material_override = _bar_mat
	_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bar.position.y = -0.03
	_bar.visible = show_health
	_plate.add_child(_bar)
	_apply_bar()


## Health bar fill and colour (green, amber, red).
func _apply_bar() -> void:
	if _bar_mat != null:
		var hp := _hp if _alive else 0.0
		var col := Color("#22c55e") if hp > 0.5 else (Color("#f59e0b") if hp > DIM_BELOW else Color("#ef4444"))
		_bar_mat.set_shader_parameter("fill", hp)
		_bar_mat.set_shader_parameter("tint", col)

func _unshaded(m: StandardMaterial3D, prio: int) -> void:
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.no_depth_test = true
	m.render_priority = 10 + prio
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

func _build_ring() -> void:
	_ring = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2.ONE * RING_SIZE
	_ring.mesh = pm
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = RING_SHADER
	_ring_mat.render_priority = 2
	_ring.material_override = _ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.top_level = true   # stays flat and screen-aligned whatever way the soldier turns
	add_child(_ring)

## Ring colour when it should differ from the kit (dark kits get a lifted ring so it reads on a dark floor).
func set_ring_color(c: Color) -> void:
	_ring_mat.set_shader_parameter("kit", c)

## Screen-up direction in world (x, z) for the arc's "top" (the viewer sets it from the camera side).
func set_ring_up(up: Vector2) -> void:
	_ring_mat.set_shader_parameter("view_up", up)

func _update_ring(delta: float) -> void:
	_hp_trail = maxf(_hp, _hp_trail - delta * RING_DRAIN) if _hp_trail > _hp else _hp
	var want := 1.0 if _alive else 0.0
	_ring_alpha = move_toward(_ring_alpha, want, delta * (6.0 if _alive else 4.0))
	_ring.visible = show_ring and _ring_alpha > 0.01
	if not _ring.visible:
		return
	var pop := 1.0 + (0.3 * sin(PI * _spawn_left / SPAWN_TIME) if _spawn_left > 0.0 else 0.0)
	_ring.global_position = Vector3(global_position.x, 0.12, global_position.z)
	_ring.scale = Vector3.ONE * ring_scale * pop
	_ring_mat.set_shader_parameter("hp", _hp if _alive else 0.0)
	_ring_mat.set_shader_parameter("trail", _hp_trail if _alive else 0.0)
	_ring_mat.set_shader_parameter("alpha", _ring_alpha)
	_ring_mat.set_shader_parameter("emphasis", 1.0 if emphasised else 0.0)


## A faint, slowly pulsing ring on the floor around a soldier the enemy squad has called as its target.
func _update_mark(delta: float) -> void:
	if not _mark_on and _mark == null:
		return
	if _mark == null:
		_mark = MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 1.22
		tm.outer_radius = 1.34
		_mark.mesh = tm
		_mark_mat = StandardMaterial3D.new()
		_mark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mark_mat.albedo_color = Color(1.0, 0.78, 0.25, 0.0)
		_mark.material_override = _mark_mat
		_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mark.top_level = true
		add_child(_mark)
	_mark_t = move_toward(_mark_t, 1.0 if _mark_on else 0.0, delta * 6.0)
	_mark.visible = _mark_t > 0.01
	if not _mark.visible:
		return
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
	_mark.global_position = Vector3(global_position.x, 0.16, global_position.z)
	_mark.scale = Vector3(1.0, 0.04, 1.0) * (1.0 + 0.06 * pulse)
	_mark_mat.albedo_color.a = _mark_t * (0.35 + 0.25 * pulse)
