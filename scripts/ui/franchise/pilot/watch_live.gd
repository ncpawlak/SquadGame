class_name WatchLive
extends Node
## Franchise watch, fully physical (live fire with nobody piloted): the viewer is the resolver for every combatant. The engine
## still decides who moves where and who shoots at whom (MatchPilot with soldier_id -1: no one is driven), but no dice are
## rolled; every round flies through PilotFire / BulletPool and hits whatever is really there on the drawn pose (PilotHitboxes
## follows each actor's bones, synced before the actors animate, so you are hit where you are seen). Damage comes only from
## rounds (MatchPilot.land_from).
## Every round is logged as it ends (PilotFire.log, entry fields in PilotFire._log); the replay plays that log back.
## Sim to End (and anything else that finishes the match at once) calls handoff(): the rounds still queued go back in the
## magazines, the resolver comes off and the rest is the engine's dice.
## PLAY and the watch share this path: when a person takes a soldier (PilotMode.attach) the viewer hands off to PilotMode,
## and back here when he hands the soldier back (MatchViewer3D._live_tick).

var viewer: MatchViewer3D
var pilot: MatchPilot
var bullets: BulletPool
var colliders: FpsArena
var hitboxes: PilotHitboxes
var fire: PilotFire
## PilotFire / PilotHitboxes read these from their host; nobody is piloted here.
var weapon: FpsWeapon = null
var body: PilotBody = null
var hud: PilotHud = null
var spectate: PilotSpectate = null
var _root: Node3D


static func attach(v: MatchViewer3D) -> WatchLive:
	var w := WatchLive.new()
	w.name = "WatchLive"
	w.viewer = v
	w.pilot = MatchPilot.attach(v.engine, -1)
	w._build()
	v.add_child(w)
	return w


func _build() -> void:
	_root = Node3D.new()
	_root.name = "LiveFire"
	viewer._world.add_child(_root)
	colliders = FpsArena.make(viewer.engine.arena, {"colliders_only": true})
	_root.add_child(colliders)
	bullets = BulletPool.new()
	bullets.name = "Bullets"
	_root.add_child(bullets)
	bullets.with_visual()
	hitboxes = PilotHitboxes.new(self, _root)
	hitboxes.lazy = true   # only whoever a ray may meet is posed (PilotHitboxes.touch)
	bullets.before_ray = hitboxes.touch
	fire = PilotFire.new(self, hitboxes)
	fire.rng.seed = (viewer.match_ref.match_seed if viewer.match_ref != null else 0) ^ 0x11fe
	fire.log = viewer.live_log   # one log for the match (PLAY spells write to it too)
	fire.log_rounds = true
	pilot.resolver = fire


## Every round that ended so far, in order.
func round_log() -> Array[Dictionary]:
	return fire.log


## Whether rounds fly this frame: the match is on (not paused, held at a card, in the intro, a replay or over).
func _live() -> bool:
	var v := viewer
	return not v.paused and not v._hold and v.intro == null and not v.engine.finished and v._clock >= v._hold_until \
		and v._rp == MatchViewer3D.Replay.NONE


## Called by the viewer every frame after the engine stepped and before the actors animate (so the hitboxes are where the
## bodies were drawn last frame: hit what you see).
func frame(delta: float) -> void:
	hitboxes.sync()
	bullets.tier = LiveFireBudget.tier(viewer.low_quality)
	for id: int in viewer.actors:
		(viewer.actors[id] as SoldierActor).external_fire = true   # every round is drawn by the bullet pool
	if viewer.paused:
		hitboxes.release()
		return   # rounds in the air wait for play
	if _live():
		var d := delta * viewer.speed * viewer.clutch_time_scale()
		fire.update(d, true)
		bullets.step(d)
	else:
		fire.update(0.0, false)
		bullets.clear()
	hitboxes.release()


## Ends live fire (Sim to End, a person taking a soldier, the viewer closing): the rounds still to fire go back in their
## shooters' magazines (and off their shot counts), the rounds in the air vanish, the engine rolls dice again.
func handoff() -> void:
	for v: Dictionary in fire._q:
		var c: MatchEngine.Combatant = viewer._by_id.get(int(v["from"]))
		pilot.refund(c, (v["times"] as Array).size())
	fire._q.clear()
	bullets.clear()
	pilot.resolver = null
	pilot.detach()
	for id: int in viewer.actors:
		(viewer.actors[id] as SoldierActor).external_fire = false
	if is_instance_valid(_root):
		_root.queue_free()
	queue_free()


## (PilotHitboxes: a round of the person's; there is none here.)
func _hit(_id: int, _amount: float, _head: bool, _region := &"", _from := Vector3.INF, _bone := "") -> void:
	pass
