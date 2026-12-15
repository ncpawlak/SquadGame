class_name FranchiseSettings
extends RefCounted
## Per-franchise options chosen at team select and editable later in the in-game settings.
## Stored on Season.settings (the generic save serializer picks the fields up automatically; old
## saves simply keep these defaults). apply() pushes the values into the systems that read them
## (Trades.difficulty(), Fx.is_reduced()).

var trade_difficulty: int = Trades.Difficulty.NORMAL
var reduce_animations: bool = false
var fantasy_draft: bool = false
## Match viewer: the 3D broadcast view (true) or the 2D tactical map. The web build defaults to the light 2D map.
var viewer_3d: bool = not OS.has_feature("web")
## 3D viewer quality: true = no shadows or crowd, thinner particles.
## Play the broadcast intro (teams, starting fives, storylines) before a watched 3D match.
var viewer_intro: bool = true
## Show the best play of each game (and sudden-death round) again, with slow motion, before the result card.
var viewer_replay: bool = true
## After a match you sim (not watch) in a single-week sim, show the broadcast post-game recap: final score, player of the match, leaders.
var viewer_recap: bool = true
var viewer_low_quality: bool = OS.has_feature("web")
## Auto quality: the viewer starts on High and drops to Low by itself when it cannot hold about 60 fps. Picking High or Low by
## hand (the settings row or Q while watching) turns Auto off. The web build keeps its fixed Low default.
var viewer_auto_quality: bool = not OS.has_feature("web")
## Uniform style in the 3D viewer: false = solid team kits, true = camouflage in the team colours.
var viewer_camo: bool = false
## Substitutions in weeks you sim (not watch): false = Auto (the engine's rule swaps tired starters between games),
## true = Hold lineup (your starting five plays every game). AI teams are always Auto. Only matters with stamina v2 on.
var sim_subs_hold: bool = false
## The Stamina option: off = no soldier ever tires (match or week), no stamina penalties, injury-risk bumps or auto-subs.
var stamina_on: bool = true
## Player mode look: mouse and gamepad sensitivity (multipliers, PilotInput.SENS_STEPS), inverted vertical look, and the
## gamepad's aim assist (a slowdown over enemies, never a pull). The hub pushes them into PilotInput before a match.
var look_sensitivity: float = 1.0
var pad_sensitivity: float = 1.0
var invert_look: bool = false
var aim_assist: bool = true


func to_dict() -> Dictionary:
	return {
		"trade_difficulty": trade_difficulty,
		"reduce_animations": reduce_animations,
		"fantasy_draft": fantasy_draft,
		"viewer_3d": viewer_3d,
		"viewer_low_quality": viewer_low_quality,
		"viewer_auto_quality": viewer_auto_quality,
		"viewer_camo": viewer_camo,
		"viewer_intro": viewer_intro,
		"viewer_replay": viewer_replay,
		"viewer_recap": viewer_recap,
		"sim_subs_hold": sim_subs_hold,
		"stamina_on": stamina_on,
		"look_sensitivity": look_sensitivity,
		"pad_sensitivity": pad_sensitivity,
		"invert_look": invert_look,
		"aim_assist": aim_assist,
	}


static func from_dict(d: Dictionary) -> FranchiseSettings:
	var s := FranchiseSettings.new()
	s.trade_difficulty = clampi(int(d.get("trade_difficulty", s.trade_difficulty)), 0, Trades.Difficulty.HARD)
	s.reduce_animations = bool(d.get("reduce_animations", s.reduce_animations))
	s.fantasy_draft = bool(d.get("fantasy_draft", s.fantasy_draft))
	s.viewer_3d = bool(d.get("viewer_3d", s.viewer_3d))
	s.viewer_low_quality = bool(d.get("viewer_low_quality", s.viewer_low_quality))
	# saves from before Auto existed keep the quality they had chosen
	s.viewer_auto_quality = bool(d.get("viewer_auto_quality", false if d.has("viewer_low_quality") else s.viewer_auto_quality))
	s.viewer_camo = bool(d.get("viewer_camo", s.viewer_camo))
	s.viewer_intro = bool(d.get("viewer_intro", s.viewer_intro))
	s.viewer_replay = bool(d.get("viewer_replay", s.viewer_replay))
	s.viewer_recap = bool(d.get("viewer_recap", s.viewer_recap))
	s.sim_subs_hold = bool(d.get("sim_subs_hold", s.sim_subs_hold))
	s.stamina_on = bool(d.get("stamina_on", s.stamina_on))
	s.look_sensitivity = clampf(float(d.get("look_sensitivity", s.look_sensitivity)), 0.25, 3.0)
	s.pad_sensitivity = clampf(float(d.get("pad_sensitivity", s.pad_sensitivity)), 0.25, 3.0)
	s.invert_look = bool(d.get("invert_look", s.invert_look))
	s.aim_assist = bool(d.get("aim_assist", s.aim_assist))
	return s


## Pushes the values into Trades and Fx so existing code keeps reading those.
func apply() -> void:
	Trades.set_difficulty(trade_difficulty)
	Fx.set_reduced(reduce_animations)


## Pulls the current global values back in (the in-game settings cards still toggle the globals).
func sync_from_globals() -> void:
	trade_difficulty = Trades.difficulty()
	reduce_animations = Fx.is_reduced()


## Starting point for the new-franchise popup: the global defaults.
static func from_globals() -> FranchiseSettings:
	var s := FranchiseSettings.new()
	s.sync_from_globals()
	return s
