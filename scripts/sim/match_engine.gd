class_name MatchEngine
extends RefCounted
## Tick-based 5v5 match simulator on a 2D arena (ArenaMap). Deterministic for a given seed.
## The same engine drives "Sim" (simulate() runs it to the end) and "Watch" (the viewer calls
## step() in real time with `record` on and draws the visual events it emits).
##
## A match is best of 3 games, always in this order (a 2-0 skips the third):
## 1. Team Deathmatch (TDM): 1 point per kill, +TDM_WIPE_BONUS for wiping the other team; first to
##    TDM_POINTS_TO_WIN. Eliminated soldiers stay down until their whole team is wiped, then that
##    team respawns in formation at its end of the map.
## 2. King of the Hill (KOTH): a square in the middle of the map. A team banks hold time while it
##    has someone on the point and the other team doesn't (nobody scores while it's contested);
##    first to KOTH_HOLD_TO_WIN_S of total hold time. Same elimination/respawn rule as TDM.
## 3. TDM Sudden Death: elimination rounds with no respawns, first to ROUNDS_TO_WIN rounds.
##
## Movement: soldiers spawn in the Swing formation and walk (Speed, slowed by fatigue and by being
## shot at) to their slot's spot: frontmen up front, the center watching the middle lane, flexes
## running the outside lanes until their flank lands (Speed) and they collapse in with an accuracy
## bonus. A soldier who hasn't seen an enemy for a while goes hunting; frontmen close to short
## range. Tall walls block sight; crates give cover (shots through them hit less), and aware
## soldiers who get shot at duck behind the nearest cover. In KOTH, Objective IQ decides who plays
## the point, Breach pushes onto a held point and wins the fight there, and Anchor keeps the
## soldiers on the point alive and shooting straight.
##
## Shooting: each tick every soldier with an enemy in sight may get a shot off (Awareness vs target
## Agility), then fires a burst of ROUNDS_PER_BURST (5) bullets from a MAG_SIZE (20) round magazine: first bullet
## uses range accuracy, follow-ups use Grouping + Strength (recoil). Nothing is fired without a clear line of
## sight at that moment (tall props stop bullets; low cover only lowers the hit chance), and four bursts empty a
## magazine: soldiers reload when it is low and they are ducked, in cover or out of contact. Endurance limits fatigue, which builds across the whole match. Reload sets
## reload time, Composure matters when outnumbered, Teamwork drives focus fire and a small
## squad-wide bonus, Strength also absorbs damage taken, Sway steadies aim on the move, tired or at
## long range, and Awareness decides when a soldier pushes and how well a flex flanks. Weekly fatigue (Soldier.fatigue) scales down
## accuracy, speed and reaction stats via Conditioning.penalty().

const MODE_TDM := &"tdm"
const MODE_KOTH := &"koth"
const MODE_SUDDEN_DEATH := &"sudden_death"
const GAME_ORDER: Array[StringName] = [MODE_TDM, MODE_KOTH, MODE_SUDDEN_DEATH]
const GAMES_TO_WIN := 2
const MODE_NAMES := {MODE_TDM: "Team Deathmatch", MODE_KOTH: "King of the Hill", MODE_SUDDEN_DEATH: "TDM Sudden Death"}
const MODE_SHORT := {MODE_TDM: "TDM", MODE_KOTH: "KOTH", MODE_SUDDEN_DEATH: "SD"}

const TDM_POINTS_TO_WIN := 50
const TDM_WIPE_BONUS := 5
const KOTH_HOLD_TO_WIN_S := 120.0
## Sudden death: first to 4 rounds.
const ROUNDS_TO_WIN := 4
const MAX_ROUNDS := 7
const TICK_SECONDS := 0.5
## Match-day form, in rating points added to every stat for this match only: a squad-wide swing
## (the whole team is sharp or flat) plus a smaller personal one. Without it a match is hundreds of
## engagements and the better roster almost always wins; with it upsets happen like real sports.
const TEAM_FORM_SD := 12.0
const PLAYER_FORM_SD := 3.0
const FORM_LIMIT := 2.2
## Team form beyond this many points gets a line in the match log.
const FORM_NOTE := 10.0
const ROUND_TIME_LIMIT_S := 120.0
## Arena games end on the scoreboard; this only guards against a stalemate.
const ARENA_SAFETY_LIMIT_S := 1800.0
const MAX_ENGAGE_DISTANCE := 95.0
## Fatigue kept between games / by a respawning team.
const GAME_RECOVERY := 0.6
const RESPAWN_RECOVERY := 0.8
## A teammate hit below this HP is "almost eliminated": killing his attacker within
## SAVE_WINDOW_TICKS counts as a save.
const SAVE_HP := 30.0
const SAVE_WINDOW_TICKS := 6
## Movement while being shot at.
const CONTACT_ADVANCE_MULT := 0.5
## Per-tick chance of getting a shot off, before role/awareness/agility modifiers.
const BASE_ENGAGE := 0.13
const LONG_RANGE_ENGAGE_MULT := 0.75
## Ammo: a magazine holds MAG_SIZE rounds and every burst uses ROUNDS_PER_BURST of them (four bursts, then a reload).
## Each of the burst's rounds is a bullet with its own hit roll, doing BULLET_DAMAGE_SCALE of the old 3-bullet
## damage (3 / 5), so a burst hurts about as much as it used to.
const MAG_SIZE := 20
const ROUNDS_PER_BURST := 5
const BULLET_DAMAGE_SCALE := 0.6
## At or below this many rounds a soldier wants to reload as soon as it is safe (ducked, in cover or out of contact).
const LOW_MAG := 5
## Out of contact for this many ticks, a soldier with at most 2 bursts left tops up.
const QUIET_RELOAD_TICKS := 3
## Seconds to reload at Reload 0, and how much each Reload point takes off.
const RELOAD_BASE_S := 5.5
const RELOAD_STAT_S := 0.03
## The old combat model (25-round magazine, 3-round bursts, no line-of-sight recheck at the moment of firing,
## no reload tactics), kept for comparison like legacy_movement.
const LEGACY_RELOAD_BASE_S := 4.0
const LEGACY_RELOAD_STAT_S := 0.03
const LEGACY_MAG_SIZE := 25
const LEGACY_BURST := 3
const SHORT_RANGE_MAX := 15.0
const MEDIUM_RANGE_MAX := 40.0
## Shots that cross a crate hit this much less often.
const COVER_HIT_MULT := 0.6
## Ticks without seeing an enemy (once settled) before a soldier goes hunting.
const HUNT_AFTER_TICKS := 10
## How far a soldier under fire will run for cover.
const COVER_SEARCH_RADIUS := 9.0
## Contact memory: ticks after last seeing an enemy that a soldier still plays "in a fight".
const CONTACT_MEMORY := 8
## Cover-to-cover bounds reach this far (metres), scaling with Awareness.
const BOUND_RADIUS_MIN := 6.0
const BOUND_RADIUS_MAX := 14.0
## Ticks between cover decisions for a soldier in contact.
const PLAN_EVERY := 3
## Peek/duck rhythm: a soldier in cover fires for PEEK ticks, then ducks for DUCK ticks. Composure lengthens
## the peek, Awareness shortens the duck; a hurt soldier stays down longer.
const PEEK_BASE := 4
const DUCK_BASE := 2
## Extra shot chance while peeking out of cover (they stand and aim instead of firing on the move).
const PEEK_ENGAGE_MULT := 2.0
## Hit chance against a soldier hugging cover: ducked down, or mid-peek (on top of a crate between them).
const DUCKED_HIT_MULT := 0.7
const PEEKING_HIT_MULT := 0.9
## Soldiers stop closing the distance to the enemy once inside this standoff range (metres).
const FRONT_STANDOFF := 12.0
const FLEX_STANDOFF := 17.0
## A soldier at a spot this close to where his role wants him is "there".
const AT_SPOT := 3.0
## KOTH point relief: a Center at or below this HP wants to be relieved.
const HURT_HP := 50.0
## A soldier within this distance of the hill counts as arriving for relief.
const ARRIVING_DIST := 14.0
## Someone sent to the point stops using cover this close to it and commits to the dash onto the hill.
const COMMIT_DIST := 12.0
## Accuracy bonus for a Flex whose flank has landed.
const FLANK_ACC_MULT := 1.1
const POSTURE_POINT := &"point"
const POSTURE_ADVANCE := &"advancing"
const POSTURE_BOUND := &"bounding"
const POSTURE_DUCK := &"ducked"
const POSTURE_PEEK := &"peeking"
const POSTURE_FALLBACK := &"falling back"
const POSTURE_FLANK := &"flanking"
## Squared distance from the cover spot that counts as being in cover (telemetry).
const COVER_REACHED_SQ := 2.25
## --- Soldier separation and teammate awareness (see _separate, _lane_gate, _adjust_goal) ---
## When true the engine runs the old movement (soldiers walk through each other and into a teammate's line of
## fire); kept so the new behaviour can be compared against it (tools/sim_separation_compare.gd).
static var legacy_movement := false
## True runs the old combat model (see LEGACY_MAG_SIZE).
static var legacy_combat := false
## Minimum centre distance between two live soldiers (two body radii), teammates and enemies alike.
const SEPARATION_M := 0.7
## Friendly firing lane: the corridor from an engaging soldier to his target (full width 1.2 m).
const LANE_HALF := 0.6
## A mover keeps this far from a lane (a little wider than LANE_HALF so he ends up clear of it).
const LANE_AVOID := 0.75
## Ticks a mover waits for a lane to clear before he crosses anyway, by role (Frontmen lead, Centers can wait).
const LANE_PATIENCE := {Scheme.Role.FRONTMAN: 3.0, Scheme.Role.FLEX: 4.0, Scheme.Role.CENTER: 8.0}
## Ticks he then ignores lanes for, so a crossing is finished.
const LANE_IGNORE_TICKS := 10
## Steering around teammates: look this far ahead, keep this much personal space.
const STEER_RANGE := 3.0
const STEER_SPACE := 1.7
## Ticks of being held up by a soldier before the jam breaker sidesteps (a lower-priority soldier yields first).
const JAM_TICKS := 5
const JAM_SIDESTEP_M := 1.8
const NUDGE_TICKS := 6
## Hill spots of two teammates stay at least this far apart.
const HILL_SPOT_GAP := 1.6
## A cover spot this close to a teammate (or his cover spot) is taken.
const COVER_RESERVE_M := 1.6
## Ticks of having no clear shot (a teammate in the way) before the shooter sidesteps.
const SHOT_SIDESTEP_TICKS := 3
## Ticks of "enemies listed as visible but no clear line to any of them" (they stepped behind a wall since the last
## vision refresh) before a soldier stops sitting in cover and goes after them, so nobody stalemates behind a wall.
const BLIND_HUNT_TICKS := 8
## A soldier who gave up a cover spot because he lost contact does not run for cover again for this many ticks of
## the next contact: cover behind a wall has no line to the enemy, so hiding there again and again is a stalemate.
const COVER_LOCK_TICKS := 14
## Stalemate breaker (arena games): with no kill for this many ticks everybody is sent after the enemy for
## FORCE_HUNT_TICKS (out of cover, out of the spawn zone), repeated every FORCE_HUNT_TICKS while it lasts.
const LULL_TICKS := 120
const FORCE_HUNT_TICKS := 30
const REPATH_TICKS := 4
## Vision (line of sight) is refreshed every this many ticks.
const VISION_EVERY := 2
## Within this distance of a held point, the push slows down unless the soldier can Breach.
const BREACH_ZONE := 8.0
## Chance (at respawn) that a soldier plays the point, before Objective IQ.
## Metres a second flex on the same side trails the first along the flank route.
const FLANK_LANE_TRAIL := 4.0

## Opening Strike lasts this many ticks after a spawn; Retaker this many after the squad loses the hill.
const OPENING_TICKS := 16
const RETAKE_TICKS := 20
## Closer: a game is "late" once the leader has this share of the points (or hold time) needed to win.
const LATE_SHARE := 0.6

## --- Fight behaviour (Phase 1 of the advanced soldier AI): every tuning constant for it lives in this block ---
## legacy_fight = true switches all four behaviours off (the engine then reproduces the previous fight exactly);
## each behaviour also has its own flag so it can be compared alone. legacy_combat = true implies all of them off.
static var legacy_fight := false
static var fight_states := true
static var fight_rate := true
static var fight_strafe := true
static var fight_cq := true
## Phase 1b: faster advance with no enemy near (and no cover hopping while the enemy is far), and King of the Hill commitment
## driven by Objective IQ / Breach.
static var fight_sprint := true
static var fight_koth := true
## Phase 2 (teamwork): called focus fire, suppression, cover leapfrogging, trade and retaliation.
static var fight_focus := true
static var fight_suppress := true
static var fight_leap := true
static var fight_trade := true
## Phase 3 (decisions): score and mode awareness, health and ammo decisions, reaction and surprise.
static var fight_mood := true
static var fight_health := true
static var fight_react := true
## Phase 4: seek cover before standing to fire; spawn zones of either team are off limits (no firing out, no being hit in).
static var fight_cover := true
static var fight_zones := true
## King of the Hill: step in sooner when the point is empty, and send help sooner to contest a held one.
static var fight_hill := true
## Stamina v2 (docs/stamina-and-substitutions-plan.md): movement-based stamina costs, bench recovery, subs between games.
## Off = the engine is byte-for-byte the previous one.
const STAMINA_V2_DEFAULT := true  # the one switch for the whole game; flipping it changes every sim (regenerate golden and baselines)
static var stamina_v2 := STAMINA_V2_DEFAULT
## Stamina v2 tunables (fatigue is 0 fresh .. 1 spent; stamina shown to the player = 1 - fatigue). Per tick moved, before the
## Endurance scale (1 - Endurance/110): walking, sprinting, and the extra for firing a burst while moving; a flat cost per death.
static var ST_WALK := 0.0025
static var ST_SPRINT := 0.0100
static var ST_FIRE_MOVE := 0.0030
static var ST_DEATH := 0.08
## Fatigue is multiplied by this on a wiped team's respawn (RESPAWN_RECOVERY with v2 off).
static var ST_RESPAWN := 0.9
## No sprinting at or above this fatigue (stamina under 25%).
static var ST_SPRINT_CAP := 0.75
## Between games: fatigue multiplier for a soldier who played (GAME_RECOVERY is 0.6) and for one who sat out.
static var ST_PLAYED_RECOVERY := 0.6
static var ST_BENCH_RECOVERY := 0.25
## Per game, the FATIGUE_STATS ratings are scaled by (1 - this x fatigue at the start of the game).
static var ST_STAT_PENALTY := 0.15
## Auto subs: a starter below this stamina (fatigue above 1 - it) is a swap candidate; ST_VALUE_FATIGUE is how much of a
## soldier's value a full tank of fatigue costs when comparing him with a rested bench soldier.
static var ST_SUB_BELOW := 0.35
static var ST_VALUE_FATIGUE := 0.30
## Lineup choices for a team: SUBS_AUTO = the engine's rule, SUBS_HOLD = nobody comes off, SUBS_MANUAL = the match waits at each game
## break for substitute()/confirm_lineup() (the 3D viewer's sub screen).
const SUBS_AUTO := 0
const SUBS_HOLD := 1
const SUBS_MANUAL := 2


## Sets a stamina tunable by name (tools/sim_stamina_probe.gd: SET=ST_WALK=0.001,...).
static func set_stamina_tunable(tunable: String, value: float) -> void:
	match tunable:
		"ST_WALK": ST_WALK = value
		"ST_SPRINT": ST_SPRINT = value
		"ST_FIRE_MOVE": ST_FIRE_MOVE = value
		"ST_DEATH": ST_DEATH = value
		"ST_RESPAWN": ST_RESPAWN = value
		"ST_SPRINT_CAP": ST_SPRINT_CAP = value
		"ST_PLAYED_RECOVERY": ST_PLAYED_RECOVERY = value
		"ST_BENCH_RECOVERY": ST_BENCH_RECOVERY = value
		"ST_STAT_PENALTY": ST_STAT_PENALTY = value
		"ST_SUB_BELOW": ST_SUB_BELOW = value
		"ST_VALUE_FATIGUE": ST_VALUE_FATIGUE = value
		_: push_error("unknown stamina tunable %s" % tunable)
## (These are static vars rather than consts only so tools/sim_ai_probe.gd can try values: SET=NAME=value,... )
## All ratings go through one smooth curve: 0 at FIGHT_CURVE_LO, 1 at FIGHT_CURVE_HI (a 45 soldier is ~0.1, a 95 one 1).
static var FIGHT_CURVE_LO := 0.2
static var FIGHT_CURVE_HI := 0.95
## 1 Engagement states. Once a soldier sees an enemy he is committed for COMMIT_MIN..MAX ticks (Composure), refreshed by
## every sighting: he does not go hunting or run back to his role goal, he pushes the last known contact. A committed
## soldier stops closing the distance at FIGHT_HOLD_M by role (instead of walking on to a shorter role standoff under fire).
const ENG_ADVANCE := 0
const ENG_ENGAGE := 1
const ENG_HOLD := 2
const ENG_REPOSITION := 3
const ENG_RETREAT := 4
const ENG_NAMES := ["advance", "engage", "hold", "reposition", "retreat"]
static var COMMIT_MIN_TICKS := 6
static var COMMIT_MAX_TICKS := 24
static var FIGHT_HOLD_M := {Scheme.Role.FRONTMAN: 20.0, Scheme.Role.FLEX: 26.0, Scheme.Role.CENTER: 32.0}
## A committed soldier in cover only bounds on toward his role goal this often compared with before.
static var COMMIT_BOUND_MULT := 0.3
## 2 Fire rate by distance. Every shot chance is scaled by RATE_BASE_MULT and by the soldier's own skill (Reload,
## Grouping, Composure: RATE_SKILL_MIN..MAX); closer than CLOSE_FADE_M it rises smoothly to CLOSE_RANGE_MULT at melee
## (strength of that boost 0.5..1.25 by skill), and an enemy within REACT_RANGE gets a floor on the shot chance
## (REACT_FLOOR_MIN..MAX by skill: a slow soldier still hesitates, a sharp one answers at once).
static var RATE_BASE_MULT := 1.3
static var RATE_SKILL_MIN := 0.85
static var RATE_SKILL_MAX := 1.2
## Extra damping of the shot chance at long range (on top of LONG_RANGE_ENGAGE_MULT): nobody blazes away at 40 m+.
static var FAR_RATE_MULT := 0.75
static var CLOSE_RANGE_MULT := 2.0
static var CLOSE_FADE_M := 22.0
static var CLOSE_GAIN_MIN := 0.5
static var CLOSE_GAIN_MAX := 1.25
static var REACT_RANGE := 3.0
static var REACT_FLOOR_MIN := 0.3
static var REACT_FLOOR_MAX := 0.9
## A planted shooter (engaged or holding, not moving) gets this accuracy bonus x (0.6..1.4 by Sway): standing a fight
## out is worth more than walking through it.
static var PLANT_ACC_BONUS := 0.3
## 3 Strafe and fire. A committed soldier standing in the open steps side to side (alternating, kept within
## STRAFE_LEASH_M of where he stood) in bursts of STRAFE_ON_TICKS; the share of time he does it rises with Sway and
## Agility (STRAFE_DUTY_MIN..MAX). Steps run at STRAFE_SPEED_MULT of his speed (more with Agility). Firing while a
## step is taken pays the Sway penalty; a strafing target is harder to hit (STRAFE_DODGE x his Agility).
static var STRAFE_RANGE_MAX := 35.0
static var STRAFE_ON_TICKS := 3
static var STRAFE_DUTY_MIN := 0.1
static var STRAFE_DUTY_MAX := 0.7
static var STRAFE_SPEED_MULT := 0.55
static var STRAFE_LEASH_M := 2.5
static var STRAFE_DODGE := 0.14
## 4 Close quarters. An enemy within CQ_RANGE is the preferred target (weight x CQ_TARGET_MULT, scaled by Composure),
## the soldier never ducks or walks on past him, and a soldier hurt below his break HP (CQ_BREAK_HP_LOW at top
## Composure/Strength/Agility up to CQ_BREAK_HP_HIGH at the bottom) breaks away for CQ_BREAK_TICKS ticks, backing off
## from him (Agility makes the break faster; being shot at then sends him for cover as usual).
## 5 Advance. With no enemy within SPRINT_CLEAR_M in sight and nobody having fired at him for 6 ticks a soldier advances at
## SPRINT_MULT_MIN..MAX x his pace (Endurance and Speed), and beyond FAR_HOP_M he does not hop from cover to cover.
static var SPRINT_MULT_MIN := 1.45
static var SPRINT_MULT_MAX := 1.8
static var SPRINT_CLEAR_M := 45.0
static var FAR_HOP_M := 50.0
## 6 King of the Hill. A non-Center soldier within HILL_STEP_MIN..MAX m of the point (Objective IQ), plus up to
## HILL_BREACH_STEP m more when an enemy holds it (Breach), steps in to contest it whenever his team is not holding it
## alone or the enemy outnumbers him there, instead of standing off in the fight.
static var HILL_STEP_MIN := 8.0
static var HILL_STEP_MAX := 22.0
static var HILL_BREACH_STEP := 6.0
## 7 Focus fire. The squad has one called target (set by the Center, else by whoever shoots first, held CALL_HOLD_TICKS
## after the last shot at him): everyone's weight on him rises by CALL_GAIN x Teamwork x how well he spots the call
## (Awareness), and wounded enemies draw WOUNDED_GAIN x (1 - HP) x Teamwork more.
static var CALL_HOLD_TICKS := 8
static var CALL_GAIN := 1.6
static var WOUNDED_GAIN := 1.2
## 8 Suppression. Every burst at a target keeps him down: SUPPRESS_TICKS x (0.6 Grouping + 0.4 Strength of the shooter,
## x0.6..1.4) x (1 - SUPPRESS_RESIST x Composure of the target), more against a target in cover (x SUPPRESS_COVER) and
## from a Frontman (x SUPPRESS_FRONTMAN). A suppressed soldier fires at SUPPRESS_FIRE_MULT of his rate, does not peek out of
## cover or strafe, and looks for cover SUPPRESS_SEEK_MULT x as often.
static var SUPPRESS_TICKS := 3.0
static var SUPPRESS_RESIST := 0.6
static var SUPPRESS_COVER := 1.5
static var SUPPRESS_FRONTMAN := 1.25
static var SUPPRESS_FIRE_MULT := 0.7
static var SUPPRESS_SEEK_MULT := 1.8
## 9 Cover leapfrogging. A soldier about to bound waits (up to LEAP_WAIT_MAX x Teamwork ticks) while a teammate within
## LEAP_RANGE_M is bounding, so one covers while the other moves; a bounding soldier dashes LEAP_DASH_MAX x (Speed and Agility).
static var LEAP_RANGE_M := 12.0
static var LEAP_WAIT_MAX := 6.0
static var LEAP_DASH_MAX := 0.35
## 10 Trade and retaliation. When a teammate dies each living teammate within RETAL_RANGE_M turns on the killer for
## RETAL_TICKS x Teamwork ticks (weight on him x RETAL_GAIN), after a reaction delay of up to RETAL_DELAY_MAX ticks
## (shorter with Awareness); one who cannot see him heads for where he was.
static var RETAL_RANGE_M := 40.0
static var RETAL_TICKS := 10.0
static var RETAL_GAIN := 2.5
static var RETAL_DELAY_MAX := 3.0
## 11 Score and mode awareness. Each tick a team's mood is how far it leads (+) or trails (-) on the scoreboard (kills, hold
## time or rounds, relative to what wins the game, weighted up as the game goes on), -1..1. A soldier feels it as far as his
## Objective IQ: he holds ranges MOOD_HOLD x mood longer when leading (plays safe) and shorter when trailing (pushes); in King
## of the Hill a trailing soldier steps in to contest the point from HILL_PUSH_M (plus his Breach reach) x mood further, and a
## leading one from MOOD_HILL_SAFE x mood nearer.
static var MOOD_SCALE := 3.0
static var MOOD_HOLD := 0.3
static var HILL_PUSH_M := 8.0
static var MOOD_HILL_SAFE := 0.4
## 12 Health and ammo. A soldier in a fight who is hurt below his retreat HP (HEALTH_RETREAT_HIGH at Composure 0 down to
## HEALTH_RETREAT_LOW at top Composure) or whose magazine is at or below his ammo call (up to AMMO_CALL_MAX rounds with top
## Awareness, halved by top Reload since a fast reload makes the stop cheap) falls back to cover within FALLBACK_RADIUS m and
## holds there (no bounding on) for HOLD_TICKS ticks; the usual tactical reload then happens in cover.
static var HEALTH_RETREAT_HIGH := 35.0
static var HEALTH_RETREAT_LOW := 10.0
static var AMMO_CALL_MAX := 6.0
static var FALLBACK_RADIUS := 10.0
static var FALLBACK_HOLD_TICKS := 12
static var FALLBACK_COOLDOWN := 14
## 13 Reaction and surprise. An enemy appearing outside a soldier's facing cone (REACT_CONE_COS) after REACT_QUIET_TICKS
## without contact costs him up to REACT_DELAY_MAX ticks (none at top Awareness) of fire at REACT_FIRE_MULT; a hit from a
## shooter he cannot see unsettles him for up to SURPRISE_TICKS ticks (less with Awareness) the same way and turns him toward it.
static var REACT_DELAY_MAX := 3.0
static var REACT_CONE_COS := 0.34
static var REACT_QUIET_TICKS := 6
static var SURPRISE_TICKS := 3.0
static var REACT_FIRE_MULT := 0.5
## 14 Cover before the fight. A soldier who has stopped to fight at range (inside his hold distance) in the open first looks for
## cover within COVER_SEEK_RADIUS_MIN..MAX m (reach grows with his cover sense: 0.5 Awareness, 0.3 Objective IQ, 0.2
## Composure, each through the smooth curve) and goes there, retrying every COVER_SEEK_RETRY ticks; with none to be had he
## stands where he is (out of options) for COVER_SEEK_GIVEUP ticks. Not while closing in, flanking, falling back, on the
## point or with an enemy on top of him. The chance per look to bother is COVER_SEEK_MIN..1 by cover sense.
static var COVER_SEEK_RADIUS_MIN := 7.0
static var COVER_SEEK_RADIUS_MAX := 16.0
static var COVER_SEEK_MIN := 0.35
static var COVER_SEEK_RETRY := 3
static var COVER_SEEK_GIVEUP := 10
## Spawn zones: while he is inside a zone (either team's) a soldier cannot be seen as a target nor fire; goals inside a zone are
## pulled back to ZONE_EDGE_M metres outside it so nobody lingers there chasing.
## 15 Hill tightening: with nobody on the point a soldier steps in from HILL_EMPTY_MULT x his usual step distance (and a Flex
## from HILL_EMPTY_FLEX x his reading chance); to contest a held point he steps in from HILL_CONTEST_M further.
static var HILL_EMPTY_MULT := 2.2
static var HILL_EMPTY_FLEX := 1.0
static var HILL_CONTEST_M := 10.0
static var ZONE_EDGE_M := 1.5
## Protection in a zone lasts this many ticks after spawning (then he is a target again, though still unable to fire); a soldier
## in a zone heads for ZONE_EXIT_M outside it and takes no cover inside it.
static var SPAWN_PROTECT_TICKS := 20
static var ZONE_EXIT_M := 4.0
static var CQ_RANGE := 3.0
static var CQ_TARGET_MULT := 6.0
static var CQ_BREAK_HP_LOW := 12.0
static var CQ_BREAK_HP_HIGH := 55.0
static var CQ_BREAK_TICKS := 4
static var CQ_BREAK_SPEED_MULT := 0.9
## 16 Dice calibration (Phase 9: tools/calibrate_dice.gd, tests/dice_calibration_tests.gd). Only the dice read these: a burst
## rolled here rather than flown in the 3D match (live fire never reads them, and legacy_combat keeps the old dice), fitted so a
## simulated game plays out like the same game watched fully physical (tempo, hit rate by range, headshot share, hits to kill).
## DICE_ENGAGE_MULT scales the shot chance; DICE_BAND_HIT the hit roll by range band; DICE_HEAD_MULT the headshot chance and
## DICE_HEAD_DMG what a headshot does (live: the head region's x2); DICE_DAMAGE_MULT every round's damage. DICE_MODE_* trim the hit
## roll and shot chance per mode. The DICE_TILT_* dicts (rating -> coefficient) re-weigh a rating's dice effect to its live size, as a
## factor 1 + coef * (rating - 60) / 100 (neutral at 60): _FIRE the shooter's shot chance, _HIT his hit roll, _DODGE the target's
## (positive: a higher rating is harder to hit), _HEAD the shooter's headshot chance.
## Fitted against tests/baselines/live_calibration.json (identity: 1.0 multipliers, empty tilts, DICE_HEAD_DMG 2.2): the old dice
## hit far too often up close (short band ~30% vs live ~13%), took too few heads (7.5% vs 13-15%) and killed in ~40% fewer rounds;
## and it overstated grouping, composure, speed, agility, reload and endurance while understating awareness and teamwork.
static var DICE_ENGAGE_MULT := 1.5
static var DICE_BAND_HIT := {&"short": 0.46, &"medium": 0.74, &"long": 1.12}
static var DICE_MODE_HIT := {&"tdm": 1.0, &"koth": 0.755, &"sudden_death": 0.975}
static var DICE_MODE_ENGAGE := {&"tdm": 0.8, &"koth": 1.0, &"sudden_death": 0.9}
static var DICE_HEAD_MULT := 1.95
static var DICE_HEAD_DMG := 2.0
static var DICE_DAMAGE_MULT := 0.76
static var DICE_TILT_FIRE := {}
static var DICE_TILT_HIT := {&"grouping": -0.38, &"short_acc": 0.2, &"long_acc": -0.07, &"sway": -0.06, &"reload": -0.22,
	&"strength": -0.1, &"endurance": -0.2, &"awareness": 0.25, &"composure": -0.42, &"teamwork": 0.3}
static var DICE_TILT_DODGE := {&"speed": -0.45, &"agility": -0.2, &"toughness": 0.15}
static var DICE_TILT_HEAD := {&"grouping": -0.46}

const RANGE_BASE_HIT := {&"short": 0.30, &"medium": 0.20, &"long": 0.11}
const RANGE_STAT := {&"short": &"short_acc", &"medium": &"medium_acc", &"long": &"long_acc"}
## Stats reduced by pre-match fatigue.
const FATIGUE_STATS: Array[StringName] = [
	&"short_acc", &"medium_acc", &"long_acc", &"grouping", &"speed", &"agility", &"awareness", &"reload",
]


class Combatant:
	var soldier: Soldier
	var team: int
	var slot_id: StringName
	var role: Scheme.Role
	var hp := 100.0
	var alive := true
	var mag := 20
	var reload_ticks := 0
	var fatigue := 0.0
	## Condition from the weekly fatigue before the match (stamina v2 re-derives `condition` from it each game).
	var base_condition := 1.0
	## Sprinting this tick (stamina v2 costs).
	var sprinting := false
	var flank_progress := 0.0
	## Flank side this life and lane (1 = trails the other flex on the same side).
	var flank_right := false
	var flank_lane := 0
	var scheme: Scheme
	var target: Combatant = null
	## victim soldier id -> damage dealt this life (for assists)
	var damage_to: Dictionary = {}
	## 1.0 = fresh; < 1.0 scales FATIGUE_STATS for a soldier who came in tired.
	var condition := 1.0
	## Match-day form in rating points (see TEAM_FORM_SD).
	var form := 0.0
	## Enemy who last dropped this soldier below SAVE_HP, and when (for teammate saves).
	var endangered_by: Combatant = null
	var endangered_tick := -100
	## Position (metres) now and at the start of the tick (the viewer interpolates between them).
	var pos := Vector2.ZERO
	var prev_pos := Vector2.ZERO
	## KOTH: playing the point, and the spot on the hill he heads for.
	var goes_point := false
	var hill_spot := Vector2.ZERO
	var pinned_tick := -100
	## Enemies in sight (refreshed every VISION_EVERY ticks) and the last tick he saw one.
	var visible: Array = []
	var last_contact_tick := 0
	var hunting := false
	## Cover he is at or heading for (Vector2.INF = none), peeking (firing) or ducked, and when the phase flips.
	var cover_spot := Vector2.INF
	var peeking := true
	var phase_end := 0
	var plan_tick := -100
	## Closest known enemy and when he was last seen; drives cover choice.
	var threat_pos := Vector2.INF
	var threat_tick := -100
	## A hurt Center relieved on the point who has fallen back to give support fire.
	var falling_back := false
	## What he is doing this tick (for the viewer).
	var posture: StringName = &"advancing"
	## Tick of this life's start, and whether he has fired since (telemetry only).
	var spawn_tick := 0
	var engaged := false
	var waypoint := Vector2.ZERO
	var waypoint_goal := Vector2.INF
	var repath_tick := 0
	## Separation / teammate awareness (unused in legacy_movement mode).
	## Fixed per match: deterministic tie-break side (+1/-1) and yield priority (lower rank goes first).
	var steer_bias := 1.0
	var rank := 0
	## Consecutive ticks held up by a soldier, who it was, and how often that has recently needed a sidestep.
	var jam_ticks := 0
	var jam_with: Combatant = null
	var jam_count := 0
	## Forced detour (sidestep, back-off or shift out of a firing lane) and when it ends.
	var nudge_pos := Vector2.INF
	var nudge_until := -1
	## The enemy he is aiming at (even when a teammate blocks the shot) and when he last was; makes his firing lane.
	var lane_target: Combatant = null
	var lane_tick := -100
	var shot_blocked := 0
	## Consecutive acts with enemies listed as visible but none with a clear line.
	var no_shot_ticks := 0
	var cover_lock_until := -1
	var force_hunt_until := -1
	## Ticks spent waiting for a teammate's firing lane to clear, and until when he ignores lanes.
	var lane_wait := 0.0
	var lane_ignore_until := -1
	## Match ratings (morale, chemistry and pre-match fatigue applied) and role behaviour, fixed for the match.
	var _stats: Dictionary = {}
	var _behaviour: Dictionary = {}
	var _flanked_behaviour: Dictionary = {}
	## His active abilities (id -> tier), fixed for the match (see Abilities).
	var abil: Dictionary = {}
	## True from spawning or finishing a reload until his next burst (Gunslinger).
	var fresh := true
	## Fight behaviour (see FIGHT_*): state, commitment, nearest enemy in sight, strafe and break-away bookkeeping.
	var eng := 0
	var eng_until := -1
	var near_d := INF
	var strafe_ok := false
	var strafe_dir := 1.0
	var strafe_until := -1
	var strafe_on := false
	var strafe_tick := -100
	var strafe_anchor := Vector2.INF
	var break_until := -1
	var break_ready := -1
	var break_dir := Vector2.ZERO
	## Rating-derived fight constants, fixed for the match (see setup_fight).
	var rate_mult := 1.0
	var close_gain := 1.0
	var react_floor := 0.5
	var commit_ticks := 12
	var strafe_duty := 0.4
	var strafe_speed := 0.5
	var cq_skill := 0.5
	var cq_break_hp := 30.0
	var cq_target := 3.0
	var sprint := 1.3
	## His pace while wounded in the leg (CombatReactions.wound; 1 = unhurt), until he respawns.
	var limp := 1.0
	var focus := 0.5
	var mood_iq := 0.5
	var retreat_hp := 30.0
	var ammo_call := 5
	var react_delay := 1
	var surprise_ticks := 2
	var facing := Vector2.RIGHT
	var cover_sense := 0.5
	var seek_tick := -100
	var open_until := -1
	var zones_rule := false
	var now := 0
	var seen_tick := -100
	var react_until := -1
	var surprise_until := -1
	var fall_ready := -1
	var hold_until := -1
	var spot := 0.5
	var sup_power := 1.0
	var sup_resist := 1.0
	var leap_wait_max := 3
	var leap_dash := 1.1
	var retal_ticks := 5
	var retal_delay := 2
	var suppressed_until := -1
	var leap_wait := 0
	var retal_until := -1
	var retal_start := 0
	var retal_pos := Vector2.INF
	var retal_target: Combatant = null
	var hill_step := 14.0
	var breach_step := 3.0

	func setup(weather: Weather = null) -> void:
		abil = Abilities.active_tiers(soldier)
		var eff := soldier.effective_stats()
		for s in Stats.ALL:
			var v := float(eff[s])
			if condition < 1.0 and FATIGUE_STATS.has(s):
				v *= condition
			var wet := weather.penalty(s) if weather != null else 0.0
			_stats[s] = clampf(v + form - wet, 1.0, 110.0)
		var b: Dictionary = Scheme.ROLE_BEHAVIOUR[role]
		for key in b:
			_behaviour[key] = b[key]
			_flanked_behaviour[key] = b.get("flanked_" + String(key), b[key])
		setup_fight()

	## Smooth rating curve for the fight behaviours: 0 (weak) .. 1 (elite).
	func curve(rating: float) -> float:
		return smoothstep(MatchEngine.FIGHT_CURVE_LO, MatchEngine.FIGHT_CURVE_HI, rating / 100.0)

	## Turns his ratings into the fight constants once, so no per-tick work is needed. Fire rate and close-range
	## reaction: Reload, Grouping, Composure. Commitment: Composure. Strafe: Sway and Agility. Close quarters:
	## Composure, Strength, Agility.
	func setup_fight() -> void:
		var co := curve(stat(Stats.COMPOSURE))
		var fire := curve(stat(Stats.RELOAD)) * 0.4 + curve(stat(Stats.GROUPING)) * 0.3 + co * 0.3
		rate_mult = lerpf(MatchEngine.RATE_SKILL_MIN, MatchEngine.RATE_SKILL_MAX, fire)
		close_gain = lerpf(MatchEngine.CLOSE_GAIN_MIN, MatchEngine.CLOSE_GAIN_MAX, fire)
		react_floor = lerpf(MatchEngine.REACT_FLOOR_MIN, MatchEngine.REACT_FLOOR_MAX, fire)
		commit_ticks = roundi(lerpf(MatchEngine.COMMIT_MIN_TICKS, MatchEngine.COMMIT_MAX_TICKS, co))
		var ag := curve(stat(Stats.AGILITY))
		strafe_duty = lerpf(MatchEngine.STRAFE_DUTY_MIN, MatchEngine.STRAFE_DUTY_MAX, curve(stat(Stats.SWAY)) * 0.6 + ag * 0.4)
		strafe_speed = MatchEngine.STRAFE_SPEED_MULT * (0.8 + 0.4 * ag)
		cq_skill = co * 0.5 + curve(stat(Stats.STRENGTH)) * 0.3 + ag * 0.2
		cq_break_hp = lerpf(MatchEngine.CQ_BREAK_HP_HIGH, MatchEngine.CQ_BREAK_HP_LOW, cq_skill)
		cq_target = 1.0 + (MatchEngine.CQ_TARGET_MULT - 1.0) * (0.4 + 0.6 * co)
		var tw := curve(stat(Stats.TEAMWORK))
		focus = tw
		mood_iq = curve(stat(Stats.OBJ_IQ))
		retreat_hp = lerpf(MatchEngine.HEALTH_RETREAT_HIGH, MatchEngine.HEALTH_RETREAT_LOW, co)
		ammo_call = roundi(MatchEngine.AMMO_CALL_MAX * curve(stat(Stats.AWARENESS)) * (1.0 - 0.5 * curve(stat(Stats.RELOAD))))
		react_delay = roundi(MatchEngine.REACT_DELAY_MAX * (1.0 - curve(stat(Stats.AWARENESS))))
		surprise_ticks = roundi(MatchEngine.SURPRISE_TICKS * (1.0 - 0.7 * curve(stat(Stats.AWARENESS))))
		spot = 0.5 + 0.5 * curve(stat(Stats.AWARENESS))
		sup_power = lerpf(0.6, 1.4, curve(stat(Stats.GROUPING)) * 0.6 + curve(stat(Stats.STRENGTH)) * 0.4)
		sup_resist = 1.0 - MatchEngine.SUPPRESS_RESIST * co
		leap_wait_max = roundi(MatchEngine.LEAP_WAIT_MAX * tw)
		leap_dash = 1.0 + MatchEngine.LEAP_DASH_MAX * (curve(stat(Stats.SPEED)) * 0.5 + ag * 0.5)
		retal_ticks = roundi(MatchEngine.RETAL_TICKS * (0.4 + 0.6 * tw))
		retal_delay = roundi(MatchEngine.RETAL_DELAY_MAX * (1.0 - curve(stat(Stats.AWARENESS))))
		sprint = lerpf(MatchEngine.SPRINT_MULT_MIN, MatchEngine.SPRINT_MULT_MAX, curve(stat(Stats.ENDURANCE)) * 0.5 + curve(stat(Stats.SPEED)) * 0.5)
		hill_step = lerpf(MatchEngine.HILL_STEP_MIN, MatchEngine.HILL_STEP_MAX, curve(stat(Stats.OBJ_IQ)))
		breach_step = MatchEngine.HILL_BREACH_STEP * curve(stat(Stats.BREACH))
		cover_sense = 0.5 * curve(stat(Stats.AWARENESS)) + 0.3 * curve(stat(Stats.OBJ_IQ)) + 0.2 * curve(stat(Stats.COMPOSURE))

	func stat(s: StringName) -> float:
		return _stats[s]

	## His tier (0 = none) in ability `id`.
	func ab(id: StringName) -> int:
		return int(abil.get(id, 0))

	func flanked() -> bool:
		return role == Scheme.Role.FLEX and flank_progress >= 1.0

	## In his own spawn zone, where nobody may fire on him.
	func spawn_safe() -> bool:
		if zones_rule:
			# Protected only for a short while after (re)spawning, so nobody can sit in a zone for the cover.
			return in_zone() and now - spawn_tick <= MatchEngine.SPAWN_PROTECT_TICKS
		return ArenaMap.in_spawn_zone(team, pos)

	## Inside either team's spawn zone (with the zone rule on): no firing out.
	func in_zone() -> bool:
		return ArenaMap.in_spawn_zone(0, pos) or ArenaMap.in_spawn_zone(1, pos)

	func on_point() -> bool:
		return alive and ArenaMap.on_hill(pos)

	## Hugging his cover spot.
	func in_cover() -> bool:
		return cover_spot != Vector2.INF and pos.distance_squared_to(cover_spot) < COVER_REACHED_SQ

	## Ducked down behind cover: no shooting until he peeks again.
	func ducked() -> bool:
		return in_cover() and not peeking

	func behaviour(key: String) -> float:
		return _flanked_behaviour[key] if flanked() else _behaviour[key]


## Emit visual events (shots, kills, respawns, game/round boundaries) for the match viewer.
## Bursts fired with an empty magazine or mid-reload (must stay 0; the tests read it).
var ammo_violations := 0
var record := false
## A person driving one soldier in place of the AI (player mode, see MatchPilot); null = everyone is the AI.
var pilot: MatchPilot = null
## Visual events since the viewer last drained them. Each has "t" (type) plus details.
var visual_events: Array[Dictionary] = []
## [team 0 combatants, team 1 combatants]
var squads: Array = []
var finished := false
## Match-day form per squad, in rating points (see TEAM_FORM_SD).
var team_form: Array[float] = [0.0, 0.0]
## The squad's called target per team and the tick it was last shot at (focus fire).
var call_target: Array = [null, null]
## Each team's mood (see MOOD_SCALE), refreshed every tick.
var mood: Array[float] = [0.0, 0.0]
var _call_tick: Array[int] = [-100, -100]

## Fight behaviours active in this match (the static flags read once in start(), so one match never mixes modes).
var _f_states := false
var _f_rate := false
var _f_strafe := false
var _f_cq := false
var _f_sprint := false
var _f_koth := false
var _f_focus := false
var _f_suppress := false
var _f_leap := false
var _f_trade := false
var _f_mood := false
var _f_health := false
var _f_react := false
var _f_cover := false
var _f_zones := false
var _f_hill := false

var _rng := RandomNumberGenerator.new()
var _result: MatchResult
var _mode: StringName = MODE_TDM
var _game_number := 0
var _round_number := 0
var _tick := 0
var _live := LivePace.new()   # live fire's movement (Agility's recovery)
var _everyone: Array = []
## Arena scoreboard for the current game: TDM points or KOTH hold seconds.
var _arena_score: Array[float] = [0.0, 0.0]
var _game_over := false
var _game: Dictionary = {}
## Rating points the home crowd adds to the home squad (see Market.crowd_edge), set by start().
var crowd := 0.0
## The field this match is played on (set by start()).
var arena: ArenaMap
## The weather it is played in (clear unless start() is given some).
var weather: Weather
var _last_kill_tick := 0
var _need_game := true
var _need_round := false
var _holder := -1
## Per squad: the tick the hill was last lost (for Retaker).
var _hill_lost_tick: Array[int] = [-1000, -1000]
var _clutch_candidate: Combatant = null
## True until the first kill of a game (or sudden-death round): that kill is the opening kill.
var _opening_open := false

## --- Stamina v2: lineup decisions between games ---
## SUBS_AUTO / SUBS_HOLD / SUBS_MANUAL per team (set before start(); the caller's choice, never read from the Team).
var team_sub_mode: Array[int] = [SUBS_AUTO, SUBS_AUTO]
## Per team: slot_id -> Soldier on the floor (a copy of the lineup; Team.lineup is never touched) and the healthy bench.
var _floor: Array[Dictionary] = [{}, {}]
var _bench: Array = [[], []]
## Fatigue of soldiers off the floor (id -> fatigue) and the match-day form of everyone who has appeared (id -> rating points).
var _rest: Dictionary = {}
var _form: Dictionary = {}
var _awaiting := false
var _confirmed: Array[bool] = [false, false]
## Per squad accuracy edge from the scheme matchup: [tdm/sudden death, koth].
var _scheme_edge: Array = [[0.0, 0.0], [0.0, 0.0]]
## Offseason scrimmage: nobody tires and weekly fatigue is ignored (set before start(); default false so every
## ordinary match, and tests/engine_golden.gd, is untouched).
var fatigue_free := false


static func simulate(team_a: Team, team_b: Team, seed_value: int, field: ArenaMap = null, wx: Weather = null, crowd_edge := 0.0,
		sub_modes: Array[int] = [SUBS_AUTO, SUBS_AUTO], no_fatigue := false) -> MatchResult:
	var engine := MatchEngine.new()
	engine.fatigue_free = no_fatigue
	engine.team_sub_mode = sub_modes.duplicate()
	engine.start(team_a, team_b, seed_value, field, wx, crowd_edge)
	while engine.step():
		pass
	return engine.result()


## Switches every fight behaviour off (true) or on (false); the probe and the comparison tools use it.
static func set_fight_legacy(value: bool) -> void:
	legacy_fight = value


static func mag_size() -> int:
	return LEGACY_MAG_SIZE if legacy_combat else MAG_SIZE


static func mode_name(mode: StringName) -> String:
	return MODE_NAMES.get(mode, String(mode))


func result() -> MatchResult:
	return _result


func mode() -> StringName:
	return _mode


func game_number() -> int:
	return _game_number


func round_number() -> int:
	return _round_number


## Seconds into the current game (sudden death: into the current round).
func clock_s() -> float:
	return _tick * TICK_SECONDS


## Current game's scoreboard: TDM points, KOTH hold seconds or sudden-death rounds.
func game_score() -> Array:
	if _mode == MODE_SUDDEN_DEATH:
		return _game.get("score", [0, 0]).duplicate()
	return [_arena_score[0], _arena_score[1]]


## KOTH: 0/1 = that team alone on the hill, 2 = contested, -1 = empty.
func hill_state() -> int:
	if _mode != MODE_KOTH or squads.is_empty():
		return -1
	var a := _on_point_count(squads[0]) > 0
	var b := _on_point_count(squads[1]) > 0
	if a and b:
		return 2
	if a:
		return 0
	if b:
		return 1
	return -1


## `field` is the home team's field (team_a is home); the legacy field when omitted. `wx` is the
## match weather (clear when omitted).
func start(team_a: Team, team_b: Team, seed_value: int, field: ArenaMap = null, wx: Weather = null, crowd_edge := 0.0) -> void:
	var fight_on := not legacy_fight and not legacy_combat
	_f_states = fight_on and fight_states
	_f_rate = fight_on and fight_rate
	_f_strafe = fight_on and fight_strafe
	_f_cq = fight_on and fight_cq
	_f_sprint = fight_on and fight_sprint
	_f_koth = fight_on and fight_koth
	_f_focus = fight_on and fight_focus
	_f_suppress = fight_on and fight_suppress
	_f_leap = fight_on and fight_leap
	_f_trade = fight_on and fight_trade
	_f_mood = fight_on and fight_mood
	_f_health = fight_on and fight_health
	_f_react = fight_on and fight_react
	_f_cover = fight_on and fight_cover
	_f_zones = fight_on and fight_zones
	_f_hill = fight_on and fight_hill
	arena = field if field != null else ArenaMap.legacy()
	arena.ensure_built()
	weather = wx if wx != null else Weather.clear()
	weather.prepare(arena)
	_rng.seed = seed_value
	_result = MatchResult.new()
	_result.match_seed = seed_value
	_result.weather_kind = weather.kind
	_result.weather_level = weather.level
	_result.surface = arena.surface
	_result.teams = [team_a, team_b]
	team_form = [_roll_form(TEAM_FORM_SD), _roll_form(TEAM_FORM_SD)]
	crowd = crowd_edge
	team_form[0] += crowd
	_result.crowd = crowd
	_floor = [{}, {}]
	_bench = [[], []]
	_rest = initial_fatigue.duplicate() if stamina_v2 else {}
	_form = {}
	_awaiting = false
	_confirmed = [false, false]
	squads = [_build_squad(team_a, 0), _build_squad(team_b, 1)]
	_everyone = squads[0] + squads[1]
	_result.starters = [squads[0].map(func(c: Combatant) -> int: return c.soldier.id), squads[1].map(func(c: Combatant) -> int: return c.soldier.id)]
	_scheme_edge = [
		[team_a.scheme.edge_vs(team_b.scheme), team_a.scheme.edge_vs(team_b.scheme, true)],
		[team_b.scheme.edge_vs(team_a.scheme), team_b.scheme.edge_vs(team_a.scheme, true)],
	]
	_result.events.append("=== %s vs %s (seed %d) ===" % [team_a.name, team_b.name, seed_value])
	_result.events.append("%s OVR %d | %s OVR %d" % [team_a.abbrev, team_a.team_ovr(), team_b.abbrev, team_b.team_ovr()])
	if not weather.is_clear():
		_result.events.append("Weather: %s. %s" % [weather.label(), weather.effect_text()])
	for i in 2:
		if team_form[i] >= FORM_NOTE:
			_result.events.append("%s look razor sharp in warmups." % _result.teams[i].abbrev)
		elif team_form[i] <= -FORM_NOTE:
			_result.events.append("%s look flat in warmups." % _result.teams[i].abbrev)


## Starts the engine part-way through a match, for "sim the rest" of a match played elsewhere (the 3D game):
## `first_game_index` games (0-based index into GAME_ORDER) are already done and the sides have won
## `games_won_a`/`games_won_b` of them. The result holds only the games simulated from here, with the
## running games-won score and box lines for everyone (callers merge those into the games they kept).
func start_from(team_a: Team, team_b: Team, seed_value: int, field: ArenaMap, wx: Weather, crowd_edge: float,
		first_game_index: int, games_won_a: int, games_won_b: int) -> void:
	start(team_a, team_b, seed_value, field, wx, crowd_edge)
	_game_number = first_game_index
	_result.score = [games_won_a, games_won_b]


func _roll_form(sd: float) -> float:
	return clampf(_rng.randfn(0.0, sd), -sd * FORM_LIMIT, sd * FORM_LIMIT)


## Advances one tick (starting the next game or round first if one just ended).
## Returns false once the match is over.
func step() -> bool:
	if finished:
		return false
	if _need_game:
		if stamina_v2 and not _result.games.is_empty() and not _lineups_ready():
			return true  # waiting at a game break for a manual team's sub screen (nothing ticks)
		_need_game = false
		_begin_game()
	elif _need_round:
		_need_round = false
		_begin_round()
	_tick += 1
	for c: Combatant in _everyone:
		c.prev_pos = c.pos
		c.now = _tick
	if _mode == MODE_SUDDEN_DEATH:
		_tick_sudden_death()
	else:
		_tick_arena()
	return not finished


func _emit(e: Dictionary) -> void:
	if record:
		visual_events.append(e)


func _build_squad(team: Team, index: int) -> Array:
	var squad: Array = []
	for slot_id in team.scheme.slot_ids():
		var s: Soldier = team.lineup.get(slot_id)
		if s == null:
			push_error("%s has no soldier in slot %s" % [team.name, slot_id])
			continue
		squad.append(_make_combatant(team, index, slot_id, s, squad.size() + 1))
		if stamina_v2:
			_floor[index][slot_id] = s
	if stamina_v2:
		var on_floor := _floor[index].values()
		for s in team.roster:
			if not on_floor.has(s) and not s.is_injured():
				_bench[index].append(s)
	return squad


## One soldier on the floor in `slot_id`. `ordinal` (1-based position in the squad) seeds his steering tie-breaks. A soldier
## who comes on later is built the same way (his box line is created on the first appearance only).
func _make_combatant(team: Team, index: int, slot_id: StringName, s: Soldier, ordinal: int) -> Combatant:
	var c := Combatant.new()
	c.soldier = s
	c.team = index
	c.slot_id = slot_id
	c.role = team.scheme.role_for_slot(slot_id)
	c.scheme = team.scheme
	c.flank_lane = team.scheme.flank_lane(slot_id)
	var late := stamina_v2 and not _result.games.is_empty()  # a substitute: nothing here may draw from the match's random stream
	if not late:
		_pick_flank_side(c)  # (a substitute's side is picked when the game starts, by _reset_life)
	c.condition = 1.0 - (Conditioning.penalty(s.fatigue) if _tires() else 0.0)
	c.base_condition = c.condition
	if stamina_v2 and _form.has(s.id):
		c.form = _form[s.id]
	elif late:
		# Own stream per soldier, so the order in which two teams' subs are confirmed cannot change the match.
		var fr := RandomNumberGenerator.new()
		fr.seed = hash([_result.match_seed, s.id])
		c.form = team_form[index] + clampf(fr.randfn(0.0, PLAYER_FORM_SD), -PLAYER_FORM_SD * FORM_LIMIT, PLAYER_FORM_SD * FORM_LIMIT)
		_form[s.id] = c.form
	else:
		c.form = team_form[index] + _roll_form(PLAYER_FORM_SD)
		_form[s.id] = c.form
	if stamina_v2 and _rest.has(s.id):
		c.fatigue = _rest[s.id]
		_rest.erase(s.id)
	c.setup(weather)
	c.pos = ArenaMap.world(index, team.scheme.spawn_of(slot_id))
	c.prev_pos = c.pos
	c.steer_bias = 1.0 if (index + ordinal) % 2 == 0 else -1.0
	c.rank = (0 if c.role == Scheme.Role.FRONTMAN else (1 if c.role == Scheme.Role.FLEX else 2)) * 100 + index * 10 + ordinal
	_result.soldiers[s.id] = s
	if not _result.box.has(s.id):
		_result.box[s.id] = {
			"team": index, "slot": slot_id, "kills": 0, "deaths": 0, "assists": 0, "shots": 0,
			"hits": 0, "headshots": 0, "damage": 0.0, "rounds_played": 0, "rounds_survived": 0,
			"clutches": 0, "saves": 0, "games": 0, "wipes": 0, "hill_s": 0.0, "caps": 0, "contest_s": 0.0,
			"opening_kills": 0, "kills_short": 0, "kills_medium": 0, "kills_long": 0, "kill_dist": 0.0,
			"bursts": 0, "fire_dist": 0.0, "distance": 0.0, "cover_s": 0.0, "first_shot_s": 0.0, "first_shot_n": 0,
		}
	else:
		_result.box[s.id]["slot"] = slot_id
	return c


# --- stamina v2: costs, game breaks and substitutions ---------------------------------------
## (None of this draws from the match's random stream (a substitute's form has its own seeded stream): a match is
## a pure function of its seed and of the lineup choices, whoever makes them, so a watched match equals a simmed one and a
## match on a worker thread equals one on the main thread.)

## Movement costs for one tick (called right after the soldier moved): standing is free, walking costs a little, sprinting
## (or a leap-frog dash) a lot, all scaled by Endurance.
func _stamina_tick(c: Combatant) -> void:
	if c.pos.distance_squared_to(c.prev_pos) <= 0.0025:
		return
	if not _tires():
		return
	var scale := maxf(0.0, 1.0 - c.stat(Stats.ENDURANCE) / 110.0)
	c.fatigue = minf(1.0, c.fatigue + (ST_SPRINT if c.sprinting else ST_WALK) * scale)


## True when soldiers of this match accrue fatigue (stamina is on and it is not a fatigue-free scrimmage).
func _tires() -> bool:
	return Conditioning.stamina_enabled and not fatigue_free


## Stamina 0..1 (1 = fresh) of a soldier of this match, on the floor or off it.
func stamina_of(soldier: Soldier) -> float:
	return 1.0 - _fatigue_of(soldier.id)


func _fatigue_of(id: int) -> float:
	for c: Combatant in _everyone:
		if c.soldier.id == id:
			return c.fatigue
	return float(_rest.get(id, 0.0))


## Fatigue of everyone who has appeared or rested so far (soldier id -> 0..1): feed it to `initial_fatigue` to resume a match
## part-way (see start_from) with the stamina it had.
func fatigue_state() -> Dictionary:
	var out := _rest.duplicate()
	for c: Combatant in _everyone:
		out[c.soldier.id] = c.fatigue
	return out


## Fatigue for soldiers at the start (set before start()/start_from(); stamina v2 only).
var initial_fatigue: Dictionary = {}
## One game, then the match is over (the Live-Fire Lab: set _game_number for the mode first). No break, no sub screen.
var single_game := false


## The next game's mode (what the sub screen is for), or &"" when the match is over.
func next_game_mode() -> StringName:
	if finished or _game_number >= GAME_ORDER.size():
		return &""
	return GAME_ORDER[_game_number]


## Between two games: everyone recovers (a soldier who played x ST_PLAYED_RECOVERY, one who sat out x ST_BENCH_RECOVERY), then each
## team's lineup is decided: SUBS_AUTO by the rule below, SUBS_HOLD not at all, SUBS_MANUAL by the caller (the match waits).
func _open_break() -> void:
	for c: Combatant in _everyone:
		c.fatigue *= ST_PLAYED_RECOVERY
	for id in _rest:
		_rest[id] = float(_rest[id]) * ST_BENCH_RECOVERY
	_confirmed = [false, false]
	for i in 2:
		if team_sub_mode[i] == SUBS_AUTO and _tires():  # Stamina off: nobody tires, so there is nothing to swap for
			_apply_plan(i, auto_sub_plan(i))
			_confirmed[i] = true
		elif team_sub_mode[i] != SUBS_MANUAL:
			_confirmed[i] = true
	_awaiting = not _lineups_ready()
	_emit({"t": "game_break", "next_mode": next_game_mode(), "awaiting": _awaiting})
	if not _awaiting:
		_finish_break()


## Both lineups are decided: the floors become combatants (team 0 first, whoever decided when, so the order of events and of box
## lines never depends on who confirmed first).
func _finish_break() -> void:
	_materialize(0)
	_materialize(1)


func _lineups_ready() -> bool:
	return _confirmed[0] and _confirmed[1]


## True while the match waits at a game break for a MANUAL team (step() then returns true without ticking).
func awaiting_lineup() -> bool:
	return stamina_v2 and _need_game and not _result.games.is_empty() and not _lineups_ready()


## True while the match waits for team `team_index` specifically.
func awaiting_team(team_index: int) -> bool:
	return awaiting_lineup() and not _confirmed[team_index]


## The sub screen's inputs for a team at a break: { mode (next game), team, floor: [{slot, role, soldier, stamina, ovr}] in slot
## order (tired: true = the auto rule would take him off), bench: [{soldier, stamina, ovr (best role), ovr_at: {slot_id: ovr}}], suggested: [{slot, out, in}] (the auto rule's
## swaps from the current state), recovery: {played, bench} multipliers }. Stamina is 0..1.
func sub_info(team_index: int) -> Dictionary:
	var team: Team = _result.teams[team_index]
	var floor_rows: Array[Dictionary] = []
	for slot_id in team.scheme.slot_ids():
		var so: Soldier = _floor[team_index].get(slot_id)
		if so == null:
			continue
		floor_rows.append({"slot": slot_id, "role": team.scheme.role_for_slot(slot_id), "soldier": so,
			"stamina": stamina_of(so), "tired": _is_tired(so), "ovr": team.ovr_in_slot(so, slot_id)})
	var bench_rows: Array[Dictionary] = []
	for so: Soldier in _bench[team_index]:
		var at := {}
		var best := 0
		for slot_id in team.scheme.slot_ids():
			at[slot_id] = team.ovr_in_slot(so, slot_id)
			best = maxi(best, at[slot_id])
		bench_rows.append({"soldier": so, "stamina": stamina_of(so), "ovr": best, "ovr_at": at})
	return {"mode": next_game_mode(), "team": team_index, "floor": floor_rows, "bench": bench_rows,
		"suggested": auto_sub_plan(team_index), "recovery": {"played": ST_PLAYED_RECOVERY, "bench": ST_BENCH_RECOVERY}}


## Puts bench soldier `incoming` into `slot_id` for the next game (the one there goes to the bench; callable repeatedly, and a
## soldier moved out can be moved back before confirm_lineup). Only while the match waits for this team. False if not allowed.
func substitute(team_index: int, slot_id: StringName, incoming: Soldier) -> bool:
	if not awaiting_team(team_index) or team_sub_mode[team_index] != SUBS_MANUAL:
		return false
	return _swap(team_index, slot_id, incoming)


## Applies the auto rule's swaps to the pending lineup (the sub screen's "Auto" button); the caller still confirms.
func use_auto_subs(team_index: int) -> void:
	if awaiting_team(team_index) and team_sub_mode[team_index] == SUBS_MANUAL:
		_apply_plan(team_index, auto_sub_plan(team_index))


## Locks the pending lineup in for the next game; the match carries on once every team that was waited for has confirmed.
func confirm_lineup(team_index: int) -> void:
	if not awaiting_team(team_index):
		return
	_confirmed[team_index] = true
	_awaiting = not _lineups_ready()
	if not _awaiting:
		_finish_break()


func _swap(team_index: int, slot_id: StringName, incoming: Soldier) -> bool:
	if not _floor[team_index].has(slot_id) or not _bench[team_index].has(incoming) or incoming.is_injured():
		return false
	var out: Soldier = _floor[team_index][slot_id]
	_bench[team_index].erase(incoming)
	_bench[team_index].append(out)
	_floor[team_index][slot_id] = incoming
	return true


func _apply_plan(team_index: int, plan: Array) -> void:
	for sw: Dictionary in plan:
		_swap(team_index, sw["slot"], sw["in"])


## Under ST_SUB_BELOW stamina at the END of the game he played; at a break his fatigue has already been multiplied by
## ST_PLAYED_RECOVERY, so the same limit is applied to that.
func _is_tired(so: Soldier) -> bool:
	return _fatigue_of(so.id) > (1.0 - ST_SUB_BELOW) * ST_PLAYED_RECOVERY


## Value of a soldier in a role right now, for the auto rule: positional OVR, less his weekly condition and the stamina he has.
func _sub_value(so: Soldier, role: Scheme.Role) -> float:
	return float(so.ovr_at_role(role)) * (1.0 - Conditioning.penalty(so.fatigue)) * (1.0 - ST_VALUE_FATIGUE * _fatigue_of(so.id))


## The deterministic auto-sub rule (a pure function of the state): a starter under ST_SUB_BELOW stamina is replaced by the bench
## soldier who is best in his slot, when that soldier is worth more right now; before Sudden Death every slot is open to a rested
## soldier who beats the one there (so rested starters come back). Biggest gains first, one swap per slot and per bench soldier.
## Returns [{slot, out: Soldier, in: Soldier}].
func auto_sub_plan(team_index: int) -> Array:
	var team: Team = _result.teams[team_index]
	var sd := next_game_mode() == MODE_SUDDEN_DEATH
	var pairs: Array = []
	var slots := team.scheme.slot_ids()
	for si in slots.size():
		var slot_id: StringName = slots[si]
		var cur: Soldier = _floor[team_index].get(slot_id)
		if cur == null:
			continue
		var tired := _is_tired(cur)
		if not tired and not sd:
			continue
		var role := team.scheme.role_for_slot(slot_id)
		var cur_val := _sub_value(cur, role)
		for bi in _bench[team_index].size():
			var b: Soldier = _bench[team_index][bi]
			if b.is_injured():
				continue
			var gain := _sub_value(b, role) - cur_val
			if gain > (0.0 if tired else 0.5):
				pairs.append({"gain": gain, "si": si, "bi": bi, "slot": slot_id, "out": cur, "in": b})
	pairs.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if not is_equal_approx(x["gain"], y["gain"]):
			return x["gain"] > y["gain"]
		if x["si"] != y["si"]:
			return x["si"] < y["si"]
		return x["bi"] < y["bi"])
	var plan: Array = []
	var used_slots := {}
	var used_bench := {}
	for pr: Dictionary in pairs:
		if used_slots.has(pr["si"]) or used_bench.has(pr["bi"]):
			continue
		used_slots[pr["si"]] = true
		used_bench[pr["bi"]] = true
		plan.append({"slot": pr["slot"], "out": pr["out"], "in": pr["in"]})
	return plan


## Turns the pending floor of a team into combatants for the next game: soldiers who left keep their fatigue (they rest), those
## who come on are built (first appearance: match-day form drawn, box line created), the sub is recorded.
func _materialize(team_index: int) -> void:
	var team: Team = _result.teams[team_index]
	var squad: Array = squads[team_index]
	var changed: Array[int] = []
	for i in squad.size():
		var c: Combatant = squad[i]
		if _floor[team_index][c.slot_id] != c.soldier:
			changed.append(i)
	if changed.is_empty():
		return
	var outs: Dictionary = {}
	for i in changed:
		var old: Combatant = squad[i]
		outs[i] = old.soldier
		_rest[old.soldier.id] = old.fatigue
		old.target = null
		old.endangered_by = null
		old.visible.clear()
	for i in changed:
		var old_soldier: Soldier = outs[i]
		var slot_id: StringName = squad[i].slot_id
		var incoming: Soldier = _floor[team_index][slot_id]
		squad[i] = _make_combatant(team, team_index, slot_id, incoming, i + 1)
		_result.subs.append({"game": _game_number + 1, "team": team_index, "slot": slot_id, "out_id": old_soldier.id, "in_id": incoming.id})
		_result.events.append("%s substitution before game %d: %s out, %s in (%s)" % [
			team.abbrev, _game_number + 1, old_soldier.tag(), incoming.tag(), slot_id])
	_everyone = squads[0] + squads[1]
	call_target = [null, null]
	_emit({"t": "subs", "team": team_index, "subs": _result.subs.filter(func(sb: Dictionary) -> bool: return sb["team"] == team_index and sb["game"] == _game_number + 1)})


# --- games and rounds ------------------------------------------------------------

func _begin_game() -> void:
	_mode = GAME_ORDER[_game_number]
	_game_number += 1
	_opening_open = true
	for c: Combatant in _everyone:
		if stamina_v2:
			# Recovery already happened at the game break (see _open_break), so a sub keeps what he came on with.
			c.condition = c.base_condition * (1.0 - ST_STAT_PENALTY * c.fatigue)
			c.setup(weather)
		else:
			c.fatigue *= GAME_RECOVERY
		_result.box[c.soldier.id]["games"] += 1
	_game = {"number": _game_number, "mode": _mode, "score": [0, 0], "winner": -1, "duration_s": 0.0, "rounds": []}
	var goal := ""
	match _mode:
		MODE_TDM:
			goal = "first to %d" % TDM_POINTS_TO_WIN
		MODE_KOTH:
			goal = "first to %d:%02d of hold time" % [int(KOTH_HOLD_TO_WIN_S) / 60, int(KOTH_HOLD_TO_WIN_S) % 60]
		_:
			goal = "first to %d rounds" % ROUNDS_TO_WIN
	_result.events.append("=== GAME %d: %s (%s) ===" % [_game_number, mode_name(_mode), goal])
	_tick = 0
	_last_kill_tick = 0
	_round_number = 0
	_arena_score = [0.0, 0.0]
	_game_over = false
	_holder = -1
	_hill_lost_tick = [-1000, -1000]
	_emit({"t": "game_start", "game": _game_number, "mode": _mode})
	if _mode == MODE_SUDDEN_DEATH:
		_begin_round()
	else:
		for squad in squads:
			_spawn(squad, true)


func _finish_game(winner: int) -> void:
	_game["winner"] = winner
	var end_fatigue := {}
	for c: Combatant in _everyone:
		_result.minutes[c.soldier.id] = float(_result.minutes.get(c.soldier.id, 0.0)) + float(_game["duration_s"])
		end_fatigue[c.soldier.id] = c.fatigue
	if stamina_v2:
		_result.game_fatigue.append(end_fatigue)
	_result.score[winner] += 1
	_result.games.append(_game)
	_result.events.append("=== Game %d -> %s %s  (games %d-%d) ===" % [_game_number, _result.teams[winner].abbrev,
		MatchResult.game_score_text(_game), _result.score[0], _result.score[1]])
	_emit({"t": "game_end", "game": _game})
	if single_game or _result.score[0] >= GAMES_TO_WIN or _result.score[1] >= GAMES_TO_WIN:
		_finish_match()
	else:
		_need_game = true
		if stamina_v2:
			_open_break()


func _finish_match() -> void:
	_result.winner_index = 0 if _result.score[0] > _result.score[1] else 1
	_pick_mvp()
	_result.events.append("=== FINAL: %s — %s wins ===" % [_result.score_line(), _result.winner().name])
	finished = true
	_emit({"t": "match_end"})
	# Break Combatant <-> Combatant reference cycles so they can be freed.
	for c: Combatant in _everyone:
		c.target = null
		c.endangered_by = null
		c.visible.clear()


func _begin_round() -> void:
	_round_number += 1
	_tick = 0
	_clutch_candidate = null
	_opening_open = true
	for c: Combatant in _everyone:
		_reset_life(c)
		c.fatigue *= 0.6  # partial recovery between rounds
		_result.box[c.soldier.id]["rounds_played"] += 1
	_settle_spawns(_everyone)
	_result.events.append("--- Round %d ---" % _round_number)
	_emit({"t": "round_start", "round": _round_number})


## Flexes on a side keep it; a middle flex picks a flank each life.
func _pick_flank_side(c: Combatant) -> void:
	if c.role != Scheme.Role.FLEX:
		return
	var side := c.scheme.flank_side(c.slot_id)
	c.flank_right = side > 0 if side != 0 else _rng.randf() < 0.5


func _reset_life(c: Combatant) -> void:
	c.hp = 100.0
	c.alive = true
	c.limp = 1.0
	c.mag = mag_size()
	c.fresh = true
	c.reload_ticks = 0
	c.flank_progress = 0.0
	c.target = null
	c.endangered_by = null
	c.damage_to.clear()
	_pick_flank_side(c)
	c.pos = ArenaMap.world(c.team, c.scheme.spawn_of(c.slot_id))
	c.prev_pos = c.pos
	c.pinned_tick = -100
	c.visible.clear()
	c.last_contact_tick = _tick
	c.spawn_tick = _tick
	c.engaged = false
	c.hunting = false
	c.cover_spot = Vector2.INF
	c.peeking = true
	c.phase_end = _tick
	c.plan_tick = -100
	c.threat_pos = Vector2.INF
	c.threat_tick = -100
	c.falling_back = false
	c.posture = POSTURE_ADVANCE
	c.waypoint_goal = Vector2.INF
	c.repath_tick = 0
	c.jam_ticks = 0
	c.jam_with = null
	c.jam_count = 0
	c.nudge_pos = Vector2.INF
	c.nudge_until = -1
	c.lane_target = null
	c.lane_tick = -100
	c.shot_blocked = 0
	c.no_shot_ticks = 0
	c.cover_lock_until = -1
	c.force_hunt_until = -1
	c.lane_wait = 0.0
	c.lane_ignore_until = -1
	c.eng = ENG_ADVANCE
	c.eng_until = -1
	c.near_d = INF
	c.strafe_ok = false
	c.strafe_until = -1
	c.strafe_on = false
	c.strafe_tick = -100
	c.strafe_anchor = Vector2.INF
	c.break_until = -1
	c.break_ready = -1
	c.suppressed_until = -1
	c.leap_wait = 0
	c.retal_until = -1
	c.retal_pos = Vector2.INF
	c.retal_target = null
	c.seek_tick = -100
	c.open_until = -1
	c.zones_rule = _f_zones
	c.seen_tick = -100
	c.react_until = -1
	c.surprise_until = -1
	c.fall_ready = -1
	c.hold_until = -1


# --- sudden death ------------------------------------------------------------------

func _tick_sudden_death() -> void:
	if _f_mood:
		_update_mood()
	_update_vision()
	var order := _everyone.duplicate()
	_shuffle(order)
	for c: Combatant in order:
		if not c.alive or (pilot != null and pilot.tick(c)):
			continue
		_advance_state(c)
		var enemies: Array = squads[1 - c.team]
		if _alive_count(enemies) == 0:
			break
		_move(c, squads[c.team], enemies)
		if stamina_v2:
			_stamina_tick(c)
		_tactical_reload(c, squads[c.team])
		if c.reload_ticks > 0:
			continue
		_act(c, squads[c.team], enemies)

	# Clutch: one soldier left alone against 2+ enemies.
	for i in 2:
		if _clutch_candidate == null and _alive_count(squads[i]) == 1 and _alive_count(squads[1 - i]) >= 2:
			_clutch_candidate = _first_alive(squads[i])

	if _tick >= int(ROUND_TIME_LIMIT_S / TICK_SECONDS) or _alive_count(squads[0]) == 0 or _alive_count(squads[1]) == 0:
		_end_round()


func _end_round() -> void:
	var score: Array = _game["score"]
	var winner := _round_winner()
	score[winner] += 1
	var survivors := [_alive_count(squads[0]), _alive_count(squads[1])]
	var round_info := {
		"number": _round_number, "mode": MODE_SUDDEN_DEATH, "winner": winner,
		"duration_s": _tick * TICK_SECONDS, "survivors": survivors, "clutch_soldier_id": -1,
	}
	for c: Combatant in _everyone:
		if c.alive:
			_result.box[c.soldier.id]["rounds_survived"] += 1
			c.soldier.add_usage(Stats.ENDURANCE, 0.5)
	if _clutch_candidate and _clutch_candidate.team == winner:
		_result.box[_clutch_candidate.soldier.id]["clutches"] += 1
		_clutch_candidate.soldier.add_usage(Stats.COMPOSURE, 4.0)
		round_info["clutch_soldier_id"] = _clutch_candidate.soldier.id
		_result.events.append("%s CLUTCH! %s wins it alone." % [_stamp(), _name(_clutch_candidate)])
	_result.rounds.append(round_info)
	_game["rounds"].append(round_info)
	_game["duration_s"] += round_info["duration_s"]
	_result.events.append("Round %d -> %s (%s)  [%d-%d]" % [
		_round_number, _result.teams[winner].abbrev, _fmt_time(_tick), score[0], score[1]])
	_emit({"t": "round_end", "round": round_info, "score": score.duplicate()})
	if score[0] >= ROUNDS_TO_WIN or score[1] >= ROUNDS_TO_WIN or _round_number >= MAX_ROUNDS:
		_finish_game(0 if score[0] > score[1] else 1)
	else:
		_need_round = true


# --- arena games (TDM / KOTH) -----------------------------------------------------------

func _tick_arena() -> void:
	if _f_mood:
		_update_mood()
	if not legacy_combat and _tick - _last_kill_tick >= LULL_TICKS and (_tick - _last_kill_tick) % FORCE_HUNT_TICKS == 0:
		for c: Combatant in _everyone:
			if c.alive:
				c.hunting = true
				c.force_hunt_until = _tick + FORCE_HUNT_TICKS
				c.cover_lock_until = _tick + FORCE_HUNT_TICKS
	if _mode == MODE_KOTH:
		_point_decisions()
	_update_vision()
	var order := _everyone.duplicate()
	_shuffle(order)
	for c: Combatant in order:
		if not c.alive or (pilot != null and pilot.tick(c)):
			continue
		_advance_state(c)
		var enemies: Array = squads[1 - c.team]
		_move(c, squads[c.team], enemies)
		if stamina_v2:
			_stamina_tick(c)
		_tactical_reload(c, squads[c.team])
		if c.reload_ticks > 0 or _alive_count(enemies) == 0:
			continue
		_act(c, squads[c.team], enemies)
		if _game_over:
			break
	if not _game_over:
		# A wiped team respawns in formation; the survivors play on where they are.
		for i in 2:
			if _alive_count(squads[i]) == 0:
				_spawn(squads[i], false)
				_result.events.append("%s %s respawn in formation." % [_stamp(), _result.teams[i].abbrev])
				_emit({"t": "respawn", "team": i})
		if _mode == MODE_KOTH:
			_score_hill()
	if _game_over or _tick >= int(ARENA_SAFETY_LIMIT_S / TICK_SECONDS):
		var winner := 0
		if _arena_score[0] != _arena_score[1]:
			winner = 0 if _arena_score[0] > _arena_score[1] else 1
		else:
			winner = _rng.randi_range(0, 1)
		_game["score"] = [int(_arena_score[0]), int(_arena_score[1])]
		_game["duration_s"] = _tick * TICK_SECONDS
		_finish_game(winner)


func _spawn(squad: Array, first: bool) -> void:
	for c: Combatant in squad:
		_reset_life(c)
		if not first:
			c.fatigue *= ST_RESPAWN if stamina_v2 else RESPAWN_RECOVERY
		c.goes_point = false
		# KOTH: Centers take the point; everyone else sets up around it until Objective IQ says otherwise.
		if _mode == MODE_KOTH and c.role == Scheme.Role.CENTER:
			_set_goes_point(c, true)
	_settle_spawns(squad)


## Respawn positions must not overlap anyone alive (a formation never does, but a team that respawns can land on
## an enemy survivor who wandered into its spawn zone) or sit inside a prop: a free spot is searched in rings.
func _settle_spawns(squad: Array) -> void:
	if legacy_movement:
		return
	for c: Combatant in squad:
		if _spot_free(c, c.pos):
			continue
		var base := c.pos
		var found := false
		for ring in range(1, 16):
			var n := 8 + ring * 4
			for k in n:
				var p := base + Vector2.from_angle(TAU * k / n + c.steer_bias) * (0.8 * ring)
				if _spot_free(c, p):
					c.pos = p
					c.prev_pos = p
					found = true
					break
			if found:
				break


func _set_goes_point(c: Combatant, value: bool) -> void:
	c.goes_point = value
	if value:
		var inner := ArenaMap.HILL.grow(-1.5)
		c.hill_spot = Vector2(_rng.randf_range(inner.position.x, inner.end.x), _rng.randf_range(inner.position.y, inner.end.y))
		if not legacy_movement:
			c.hill_spot = _reserve_hill_spot(c, c.hill_spot, inner)


## Two teammates never aim for the same spot on the hill: a spot too close to a teammate's is pushed out to the
## spacing (no random numbers, so the draw sequence is the same as without reservation).
func _reserve_hill_spot(c: Combatant, spot: Vector2, inner: Rect2) -> Vector2:
	for _pass in 4:
		var moved := false
		for a: Combatant in squads[c.team]:
			if a == c or not a.alive or not a.goes_point:
				continue
			var off := spot - a.hill_spot
			if off.length_squared() >= HILL_SPOT_GAP * HILL_SPOT_GAP:
				continue
			var dir := off.normalized() if off.length_squared() > 1e-6 else Vector2.from_angle(c.steer_bias * 1.3 + c.rank)
			spot = a.hill_spot + dir * HILL_SPOT_GAP
			spot = Vector2(clampf(spot.x, inner.position.x, inner.end.x), clampf(spot.y, inner.position.y, inner.end.y))
			moved = true
		if not moved:
			break
	return spot


## KOTH: who plays the point. Centers hold it. Objective IQ (helped by Teamwork) decides everyone else's
## timing: a Frontman or Flex relieves a hurt Center (who falls back to cover and keeps firing), a Flex
## crashes the point once an enemy contests it, a Frontman steps in when no Center is on it, and a
## Frontman standing on the point steps off when a Center is coming. Low-IQ players are slow to read
## all of this, so they leave a hurt Center alone, or stay on a point a Center is already walking onto.
func _point_decisions() -> void:
	var hill_c := ArenaMap.HILL.get_center()
	for i in 2:
		var squad: Array = squads[i]
		var enemies: Array = squads[1 - i]
		var enemy_on := _on_point_count(enemies)
		var enemy_near := 0
		for e: Combatant in enemies:
			if e.alive and e.pos.distance_to(hill_c) < BREACH_ZONE + 6.0:
				enemy_near += 1
		var pressure := maxi(enemy_on, enemy_near)
		var mine_on := _on_point_count(squad)
		# Healthy Centers on or heading to the point, and Centers arriving (alive, not yet on it).
		var center_holding := false
		var center_arriving := false
		var hurt_center: Combatant = null
		for c: Combatant in squad:
			if not c.alive or c.role != Scheme.Role.CENTER:
				continue
			if c.goes_point:
				if c.hp > HURT_HP:
					center_holding = true
				elif hurt_center == null:
					hurt_center = c
				if not c.on_point() and c.pos.distance_to(hill_c) < ARRIVING_DIST:
					center_arriving = true
		var on_count := 0
		for c: Combatant in squad:
			if c.alive and c.goes_point:
				on_count += 1
		for c: Combatant in squad:
			if not c.alive:
				continue
			var iq := c.stat(Stats.OBJ_IQ) / 100.0
			var tw := c.stat(Stats.TEAMWORK) / 100.0
			var read := 0.04 + iq * 0.32 + tw * 0.08
			if c.role == Scheme.Role.CENTER:
				if c.goes_point:
					# Hurt, and somebody is on the way or already there to take over: fall back.
					var relief := false
					for o: Combatant in squad:
						if o != c and o.alive and o.goes_point and o.role != Scheme.Role.CENTER \
								and o.pos.distance_to(hill_c) < ARRIVING_DIST:
							relief = true
					if c.hp <= HURT_HP and relief and on_count > 1:
						_set_goes_point(c, false)
						c.falling_back = true
						on_count -= 1
				elif not c.goes_point and (c.hp > HURT_HP or on_count == 0) and (not c.falling_back or on_count == 0):
					# Recovered (or the point is empty): back on it.
					_set_goes_point(c, true)
					c.falling_back = false
					on_count += 1
				continue
			if c.goes_point:
				# A non-Center on the point leaves when a Center is coming and nothing is contesting it.
				if center_holding or center_arriving:
					if on_count > 1 and pressure == 0 and _rng.randf() < read * 0.5:
						_set_goes_point(c, false)
						on_count -= 1
				elif not center_holding and hurt_center == null and on_count > 1 and pressure == 0 \
						and _rng.randf() < (1.0 - iq) * 0.01:
					_set_goes_point(c, false)
					on_count -= 1
				continue
			var chance := 0.0
			if hurt_center != null and hurt_center.on_point() and on_count <= 1:
				# Relieve the hurt Center.
				chance = read
			elif on_count == 0:
				# Nobody is on the point. Frontmen step in first; Flexes only when it is contested.
				if c.role == Scheme.Role.FRONTMAN or pressure > 0:
					chance = read
				elif _f_hill and enemy_on == 0:
					chance = read * HILL_EMPTY_FLEX
			elif enemy_on > mine_on:
				# An enemy is on the point and we aren't matching him there: Flexes crash it, Frontmen
				# (who hold the line in front of it) are slower to give it up.
				chance = read * 0.7 if c.role == Scheme.Role.FLEX else iq * 0.1
			if _f_koth and chance < 1.0 and not c.falling_back and (mine_on == 0 or enemy_on > mine_on):
				var step := c.hill_step + (c.breach_step if enemy_on > 0 else 0.0)
				if _f_hill:
					step = step * HILL_EMPTY_MULT if (enemy_on == 0 and mine_on == 0) else step + (HILL_CONTEST_M if enemy_on > mine_on else 0.0)
				if _f_mood:
					var feel: float = mood[i] * c.mood_iq
					step += (HILL_PUSH_M + c.breach_step) * maxf(0.0, -feel)
					step *= 1.0 - MOOD_HILL_SAFE * maxf(0.0, feel)
				if c.pos.distance_squared_to(hill_c) < step * step:
					chance = 1.0
			if chance > 0.0 and _rng.randf() < chance:
				_set_goes_point(c, true)
				c.soldier.add_usage(Stats.OBJ_IQ, 0.5)
				if on_count == 0 or hurt_center != null:
					_result.events.append("%s %s %s." % [_stamp(), _name(c),
						"relieves the point" if hurt_center != null else "rotates to the point"])
				on_count += 1
				if hurt_center != null:
					hurt_center = null


## Banks hold time for a team alone on the point.
func _score_hill() -> void:
	var on: Array = [_on_point_list(squads[0]), _on_point_list(squads[1])]
	if not on[0].is_empty() and not on[1].is_empty():
		for side in on:
			for c: Combatant in side:
				_result.box[c.soldier.id]["contest_s"] += TICK_SECONDS
				c.soldier.add_usage(Stats.ANCHOR, 0.1)
		return
	for i in 2:
		if on[i].is_empty():
			continue
		var before := _arena_score[i]
		var pressure := 0.0
		for c: Combatant in on[i]:
			pressure = maxf(pressure, Abilities.POWER[c.ab(&"point_controller")])
		_arena_score[i] += TICK_SECONDS * (1.0 + pressure)
		for c: Combatant in on[i]:
			_result.box[c.soldier.id]["hill_s"] += TICK_SECONDS
			c.soldier.add_usage(Stats.ANCHOR, 0.05)
		if _holder != i:
			if _holder == 1 - i:
				_hill_lost_tick[1 - i] = _tick
			_holder = i
			for c: Combatant in on[i]:
				_result.box[c.soldier.id]["caps"] += 1
				c.soldier.add_usage(Stats.OBJ_IQ, 1.0)
			_result.events.append("%s %s take the hill.  [%s - %s]" % [_stamp(), _result.teams[i].abbrev,
				_fmt_secs(_arena_score[0]), _fmt_secs(_arena_score[1])])
			_emit({"t": "hill", "team": i})
		if _arena_score[i] >= KOTH_HOLD_TO_WIN_S:
			_game_over = true
		elif int(before / 30.0) != int(_arena_score[i] / 30.0):
			_result.events.append("%s %s have held for %s.  [%s - %s]" % [_stamp(), _result.teams[i].abbrev,
				_fmt_secs(_arena_score[i]), _fmt_secs(_arena_score[0]), _fmt_secs(_arena_score[1])])


# --- movement ----------------------------------------------------------------------

func _update_vision() -> void:
	if _tick % VISION_EVERY != 1 and VISION_EVERY > 1:
		# Between refreshes just drop the dead.
		for c: Combatant in _everyone:
			if not c.visible.is_empty():
				c.visible = c.visible.filter(func(e: Combatant): return e.alive)
		return
	for c: Combatant in _everyone:
		c.visible.clear()
	var max_d2 := MAX_ENGAGE_DISTANCE * MAX_ENGAGE_DISTANCE
	# Soldiers in their own spawn zone are off limits: they never show up as targets.
	for a: Combatant in squads[0]:
		if not a.alive:
			continue
		var a_safe := a.spawn_safe()
		for b: Combatant in squads[1]:
			if not b.alive:
				continue
			var b_safe := b.spawn_safe()
			if (a_safe and b_safe and not _f_zones) or a.pos.distance_squared_to(b.pos) > max_d2 \
					or not arena.line_of_sight(a.pos, b.pos):
				continue
			if _f_zones:
				# Nobody inside a zone sees out; soldiers within their spawn protection are not seen.
				if not b_safe and not a.in_zone():
					a.visible.append(b)
				if not a_safe and not b.in_zone():
					b.visible.append(a)
				continue
			if not b_safe:
				a.visible.append(b)
			if not a_safe:
				b.visible.append(a)
	for c: Combatant in _everyone:
		if not c.visible.is_empty():
			c.last_contact_tick = _tick


## Where the soldier wants to be this tick (world coordinates).
## Nearest living enemy that can be fired on (the sim's "radio chatter": roles know roughly where the fight is).
func _nearest_enemy(c: Combatant, enemies: Array) -> Combatant:
	var nearest: Combatant = null
	var best := INF
	for e: Combatant in enemies:
		if e.alive and not e.spawn_safe():
			var d := c.pos.distance_squared_to(e.pos)
			if d < best:
				best = d
				nearest = e
	return nearest


## Where a soldier's role wants him, before cover is considered. Roles, not fixed slots: the scheme only
## supplies the spawn and the lane (y) he works.
##  Frontman: pushes up and forms the line (in KOTH, in front of the point with it behind him).
##  Center: plays behind the line (in KOTH he is on the point; this is only where he falls back to).
##  Flex: runs the flank, then wide on the enemy's side (in KOTH, wide around the point).
func _role_goal(c: Combatant, allies: Array, enemies: Array) -> Vector2:
	var koth := _mode == MODE_KOTH
	var lane := c.scheme.hold_of(c.slot_id, koth).y
	if c.falling_back:
		return ArenaMap.world(c.team, Vector2(-9.0, clampf(lane * 1.5, -12.0, 12.0)))
	match c.role:
		Scheme.Role.FRONTMAN:
			if koth:
				return ArenaMap.world(c.team, Vector2(7.0, clampf(lane * 0.8, -8.0, 8.0)))
			return ArenaMap.world(c.team, Vector2(1.0, lane))
		Scheme.Role.CENTER:
			if koth:
				return ArenaMap.world(c.team, Vector2(-9.0, lane * 0.5))
			var fx := 0.0
			var n := 0
			for a: Combatant in allies:
				if a.alive and a.role == Scheme.Role.FRONTMAN:
					fx += a.pos.x if c.team == 0 else -a.pos.x
					n += 1
			var line_x := fx / n if n > 0 else -4.0
			return ArenaMap.world(c.team, Vector2(clampf(line_x - 9.0, -30.0, -3.0), lane))
	var side := 1.0 if c.flank_right else -1.0
	if c.flank_progress < 1.0:
		var fp := ArenaMap.flank_point(c.flank_progress, c.flank_right)
		if c.flank_lane > 0:
			fp.x -= FLANK_LANE_TRAIL
		return ArenaMap.world(c.team, fp)
	if koth:
		return ArenaMap.world(c.team, Vector2(2.0, side * 13.0))
	var nearest := _nearest_enemy(c, enemies)
	return nearest.pos if nearest else ArenaMap.world(c.team, Vector2(10.0, side * 18.0))


## How close a soldier wants to get to the enemy before he stops advancing and fights from cover.
func _standoff(c: Combatant) -> float:
	match c.role:
		Scheme.Role.FRONTMAN:
			return FRONT_STANDOFF
		Scheme.Role.CENTER:
			return 30.0
	return FLEX_STANDOFF if c.flank_progress >= 1.0 else 0.0


func _update_threat(c: Combatant) -> void:
	var best := INF
	for e: Combatant in c.visible:
		var d := c.pos.distance_squared_to(e.pos)
		if d < best:
			best = d
			c.threat_pos = e.pos
			c.threat_tick = _tick


## Where he is headed this tick, and his posture. Awareness is tactics: low-Awareness soldiers charge in the
## open, mid ones duck behind cover once they're shot at, high ones plan their next cover before they're
## hit, bound from cover to cover toward where their role wants them, and peek out to fire.
func _goal(c: Combatant, allies: Array, enemies: Array) -> Vector2:
	var g := _goal_raw(c, allies, enemies)
	if _f_zones:
		if c.in_zone():
			# Out of the zone promptly, and no sitting behind cover inside it.
			var out := ArenaMap.START_X - ZONE_EXIT_M
			if c.cover_spot != Vector2.INF and (ArenaMap.in_spawn_zone(0, c.cover_spot) or ArenaMap.in_spawn_zone(1, c.cover_spot)):
				c.cover_spot = Vector2.INF
			c.posture = POSTURE_ADVANCE
			if absf(g.x) > out and signf(g.x) == signf(c.pos.x):
				g.x = signf(c.pos.x) * out
		else:
			# Nobody can be fought inside a spawn zone, so nobody is chased into one.
			var lim := ArenaMap.START_X - ZONE_EDGE_M
			g.x = clampf(g.x, -lim, lim)
	return g


func _goal_raw(c: Combatant, allies: Array, enemies: Array) -> Vector2:
	var goer := _mode == MODE_KOTH and c.goes_point
	if goer and ArenaMap.HILL.grow(COMMIT_DIST).has_point(c.pos):
		# On (or at the edge of) the point: stand and hold it, no ducking away.
		c.posture = POSTURE_POINT
		c.cover_spot = Vector2.INF
		return c.hill_spot
	_update_threat(c)
	var committed := false
	if _f_trade and _tick < c.retal_until and _tick >= c.retal_start and c.visible.is_empty() and c.retal_pos != Vector2.INF:
		# A teammate fell: he turns toward where the killer was.
		c.threat_pos = c.retal_pos
		c.threat_tick = _tick
		if _f_states:
			c.eng_until = maxi(c.eng_until, c.retal_until)
	if _f_states or _f_cq or _f_react or _f_health:
		_update_fight(c)
		if _f_cq and _tick < c.break_until:
			# Breaking away from an enemy on top of him.
			c.posture = POSTURE_FALLBACK
			return c.pos + c.break_dir * 6.0
		committed = _f_states and _tick < c.eng_until
		if _f_cq and c.near_d < CQ_RANGE and not goer and not c.in_cover():
			# An enemy is on top of him: stand and fight him, never walk past.
			c.posture = POSTURE_ADVANCE
			return c.pos
	# On the way to the point he still moves cover to cover; only on the hill does he stop.
	var want := c.hill_spot if goer else _role_goal(c, allies, enemies)
	var contact := c.threat_pos != Vector2.INF and _tick - c.threat_tick <= CONTACT_MEMORY
	if contact and not goer and not legacy_combat and (c.no_shot_ticks >= BLIND_HUNT_TICKS or _tick < c.force_hunt_until):
		# He "sees" enemies he has no line to: stop waiting behind the wall and go and find them.
		contact = false
		c.hunting = true
	var flank_run := c.role == Scheme.Role.FLEX and c.flank_progress < 1.0
	var aw := c.stat(Stats.AWARENESS) / 100.0
	if not contact:
		return _goal_no_contact(c, enemies, want, goer, committed, flank_run, aw)

	var dist := c.pos.distance_to(c.threat_pos)
	var standoff := 0.0 if goer else _standoff(c)
	if _f_mood and standoff > 0.0:
		standoff *= 1.0 + MOOD_HOLD * mood[c.team] * c.mood_iq
	if _f_sprint and not goer and dist > FAR_HOP_M and _tick - c.pinned_tick > 6 and c.cover_spot == Vector2.INF:
		# Far from the fight: no hopping from cover to cover, just advance.
		c.posture = POSTURE_FLANK if flank_run else (POSTURE_FALLBACK if c.falling_back else POSTURE_ADVANCE)
		return want
	if committed and standoff > 0.0:
		standoff = maxf(standoff, float(FIGHT_HOLD_M[c.role]))
	if c.in_cover():
		return _goal_in_cover(c, allies, want, goer, committed, aw, dist, standoff)
	if c.cover_spot != Vector2.INF:
		if _tick - c.plan_tick <= 10:
			c.posture = POSTURE_BOUND
			return c.cover_spot
		c.cover_spot = Vector2.INF  # couldn't reach it; rethink
	if _tick - c.plan_tick >= PLAN_EVERY:
		c.plan_tick = _tick
		var preplan := clampf((aw - 0.35) / 0.5, 0.0, 1.0)
		# A soldier committed to the fight who is already inside his hold range stays put instead of hopping on to more cover
		# (this skips the preplan draw for him: the draw order differs from the old fight on purpose).
		var settled := committed and standoff > 0.0 and dist <= standoff and not goer and not c.falling_back
		if not settled and not (_f_health and _tick < c.hold_until) and not (_f_leap and _leap_hold(c, allies)) and (legacy_combat or _tick >= c.cover_lock_until) and _rng.randf() < preplan and _choose_cover(c, allies, want, -4.0):
			c.posture = POSTURE_BOUND
			return c.cover_spot
	c.posture = POSTURE_POINT if goer else (POSTURE_FLANK if flank_run else (POSTURE_FALLBACK if c.falling_back else POSTURE_ADVANCE))
	# Out in the open: keep closing until inside standoff range, then stand and fight.
	if dist > standoff or c.falling_back or goer:
		return want
	if _f_cover and not goer and not flank_run and not c.falling_back and c.near_d >= CQ_RANGE and _open_cover(c, allies):
		c.posture = POSTURE_BOUND
		return c.cover_spot
	c.strafe_ok = _f_strafe and committed and dist <= STRAFE_RANGE_MAX and not (_f_suppress and _tick < c.suppressed_until)
	return c.pos


## _goal_raw when he has no contact to fight: push the last known one while committed, read a long lull and go hunting, or head
## for the role goal `want` (which may become the nearest enemy while hunting).
func _goal_no_contact(c: Combatant, enemies: Array, want: Vector2, goer: bool, committed: bool, flank_run: bool, aw: float) -> Vector2:
	if committed and not goer and not c.hunting and not flank_run and not c.falling_back:
		# Committed to the fight: push the last known contact instead of drifting back to the role goal.
		if c.pos.distance_squared_to(c.threat_pos) > 16.0:
			c.posture = POSTURE_ADVANCE
			return c.threat_pos
		c.eng_until = -1
	# A long lull: he reads it and goes looking (not Centers or Flexes holding the point's flanks).
	if not c.hunting and not flank_run and not c.falling_back and (_mode != MODE_KOTH or c.role == Scheme.Role.FRONTMAN):
		var quiet := _tick - c.last_contact_tick
		var read := HUNT_AFTER_TICKS * (1.3 - aw * 0.6)
		if quiet > read and (c.pos.distance_squared_to(want) < 9.0 or quiet > read * 4):
			c.hunting = true
	if c.hunting:
		var nearest := _nearest_enemy(c, enemies)
		if nearest:
			want = nearest.pos
	if c.cover_spot != Vector2.INF and not legacy_combat:
		c.cover_lock_until = _tick + COVER_LOCK_TICKS
	c.cover_spot = Vector2.INF
	c.peeking = true
	c.posture = POSTURE_POINT if goer else (POSTURE_FLANK if flank_run else (POSTURE_FALLBACK if c.falling_back else POSTURE_ADVANCE))
	return want


## _goal_raw for a soldier in cover with a contact: duck or peek, and bound on to the next cover when the role wants to be elsewhere.
func _goal_in_cover(c: Combatant, allies: Array, want: Vector2, goer: bool, committed: bool, aw: float, dist: float, standoff: float) -> Vector2:
	_rhythm(c, aw)
	c.posture = POSTURE_PEEK if c.peeking else POSTURE_DUCK
	# Bound on while ducked, when the role wants to be somewhere else.
	var far := c.pos.distance_to(want) > AT_SPOT and (dist > standoff or c.falling_back)
	# Someone sent to the point (or falling back) is in more of a hurry than a soldier fighting from range.
	var urgency := 0.6 + aw * 0.4 if (goer or c.falling_back) else 0.15 + aw * 0.5
	if committed and not goer and not c.falling_back:
		urgency *= COMMIT_BOUND_MULT
	if far and not c.peeking and _tick - c.plan_tick >= PLAN_EVERY and not (_f_health and _tick < c.hold_until) and not (_f_leap and _leap_hold(c, allies)) and _rng.randf() < urgency:
		c.plan_tick = _tick
		if _choose_cover(c, allies, want, 1.0):
			c.posture = POSTURE_BOUND
			return c.cover_spot
	return c.cover_spot


## A soldier standing in the open to fight at range looks for cover nearby first (see COVER_SEEK_*). True when he has a spot.
## (His chance to bother is a draw from the match's stream, taken only on the look ticks.)
func _open_cover(c: Combatant, allies: Array) -> bool:
	if _tick < c.open_until or _tick - c.seek_tick < COVER_SEEK_RETRY:
		return false
	c.seek_tick = _tick
	if _rng.randf() > lerpf(COVER_SEEK_MIN, 1.0, c.cover_sense):
		return false
	var spot := arena.find_cover(c.pos, c.threat_pos, lerpf(COVER_SEEK_RADIUS_MIN, COVER_SEEK_RADIUS_MAX, c.cover_sense),
		_cover_reserve(c), COVER_RESERVE_M, _friendly_lanes(c), LANE_AVOID)
	if spot == Vector2.INF or (_f_zones and (ArenaMap.in_spawn_zone(0, spot) or ArenaMap.in_spawn_zone(1, spot))):
		c.open_until = _tick + COVER_SEEK_GIVEUP  # out of options: he stands and fights
		return false
	c.cover_spot = spot
	c.peeking = false
	c.phase_end = 0
	c.plan_tick = _tick
	return true


## Picks the next cover spot toward `want` (hidden from the known threat, spread out from allies), and sets
## it as his destination. Better Awareness reaches further; better Teamwork avoids stacking on an ally's spot.
func _choose_cover(c: Combatant, allies: Array, want: Vector2, gain: float) -> bool:
	var aw := c.stat(Stats.AWARENESS) / 100.0
	var taken: Array = []
	for a: Combatant in allies:
		if a != c and a.alive and a.cover_spot != Vector2.INF:
			taken.append(a.cover_spot)
	var spot: Vector2
	if legacy_movement:
		spot = arena.cover_toward(c.pos, want, c.threat_pos, lerpf(BOUND_RADIUS_MIN, BOUND_RADIUS_MAX, aw),
			gain, taken, 6.0 * c.stat(Stats.TEAMWORK) / 100.0)
	else:
		spot = arena.cover_toward(c.pos, want, c.threat_pos, lerpf(BOUND_RADIUS_MIN, BOUND_RADIUS_MAX, aw),
			gain, taken, 6.0 * c.stat(Stats.TEAMWORK) / 100.0, _cover_reserve(c), COVER_RESERVE_M,
			_friendly_lanes(c), LANE_AVOID)
	if spot == Vector2.INF:
		return false
	c.cover_spot = spot
	c.peeking = false
	c.phase_end = 0
	c.soldier.add_usage(Stats.AWARENESS, 0.2)
	return true


## Peek and duck. He fires only while peeking; a reload happens ducked. Composure keeps him peeking
## longer, Awareness shortens the time he spends down, and a hurt soldier stays down longer.
func _rhythm(c: Combatant, aw: float) -> void:
	if c.reload_ticks > 0:
		c.peeking = false
		c.phase_end = _tick + 1
		return
	if _f_cq and c.near_d < CQ_RANGE:
		# Never ducks away from an enemy on top of him.
		c.peeking = true
		c.phase_end = _tick + 1
		return
	if _f_suppress and _tick < c.suppressed_until:
		# Pinned down by fire: he stays behind his cover until it eases.
		c.peeking = false
		c.phase_end = _tick + 1
		return
	if _tick < c.phase_end:
		return
	c.peeking = not c.peeking
	var comp := c.stat(Stats.COMPOSURE) / 100.0
	var ticks: int
	if c.peeking:
		ticks = PEEK_BASE + roundi(comp * 2.0) + _rng.randi_range(0, 1)
	else:
		ticks = DUCK_BASE - roundi(aw * 2.0) + _rng.randi_range(0, 1)
		if c.hp < 40.0:
			ticks += roundi((1.0 - comp) * 2.0)
	c.phase_end = _tick + maxi(1, ticks)


func _move(c: Combatant, allies: Array, enemies: Array) -> void:
	c.sprinting = false
	var goal := _goal(c, allies, enemies)
	if c.in_cover():
		_result.box[c.soldier.id]["cover_s"] += TICK_SECONDS
	if _f_states:
		_label_state(c, goal)
	if _f_strafe or _f_cq:
		if _tick < c.break_until:
			if _retreat_step(c):
				return
		elif c.strafe_ok:
			if _strafe_step(c):
				return
		else:
			c.strafe_anchor = Vector2.INF
	var aware := not legacy_movement
	if aware:
		goal = _adjust_goal(c, allies, goal)
	if c.pos.distance_squared_to(goal) < 0.04:
		c.jam_ticks = 0
		return
	# Rain and snow patches slow whoever is standing in one (the dice sim's product order is kept exactly).
	var rate := _step_rate(c) if LivePace.on(pilot) else (0.45 + c.stat(Stats.SPEED) / 100.0 * 0.9) * (1.0 - c.fatigue * 0.3) * (weather.slow_at(c.pos) * c.limp)
	if _f_sprint and _tick - c.pinned_tick > 6 and (not stamina_v2 or c.fatigue < ST_SPRINT_CAP) and _enemies_clear(c):
		rate *= _sprint_mult(c)
		c.sprinting = true
	elif _f_leap and c.posture == POSTURE_BOUND:
		rate *= c.leap_dash
		c.sprinting = true
	if _tick - c.pinned_tick <= 4:
		rate *= CONTACT_ADVANCE_MULT
	if _mode == MODE_KOTH and c.goes_point and _on_point_count(enemies) > 0:
		var to_hill := c.pos.distance_to(c.pos.clamp(ArenaMap.HILL.position, ArenaMap.HILL.end))
		if to_hill <= BREACH_ZONE:
			# Pushing onto a held point.
			rate *= 0.25 + c.stat(Stats.BREACH) / 100.0 * 0.9
			c.soldier.add_usage(Stats.BREACH, 0.2)
	if goal.distance_squared_to(c.waypoint_goal) > 4.0 or _tick >= c.repath_tick \
			or c.pos.distance_squared_to(c.waypoint) < 0.25:
		c.waypoint = arena.next_waypoint(c.pos, goal)
		c.waypoint_goal = goal
		c.repath_tick = _tick + REPATH_TICKS
	var to := c.waypoint - c.pos
	var d := to.length()
	if d < 0.001:
		return
	var dir := to / d
	if aware:
		dir = _steer(c, allies, dir, d)
	if LivePace.on(pilot):
		rate *= _live.agile(c, dir, _tick)
	var stride := minf(rate, d)
	var np := c.pos + dir * stride
	if arena.blocked(np):
		# Slide along whatever is in the way, then re-plan next tick.
		np = c.pos + Vector2(dir.x * stride, 0.0)
		if arena.blocked(np):
			np = c.pos + Vector2(0.0, dir.y * stride)
			if arena.blocked(np):
				np = c.pos
		c.repath_tick = _tick
	if aware:
		np = _lane_gate(c, allies, np, stride)
		np = _separate(c, np, stride, goal)
		_track_jam(c, np, stride, dir)
	_result.box[c.soldier.id]["distance"] += c.pos.distance_to(np)
	if _f_react and c.visible.is_empty() and np.distance_squared_to(c.pos) > 0.0025:
		c.facing = (np - c.pos).normalized()
	c.pos = np


# --- fight behaviour (engagement states, strafing, close quarters) ----------------------------
## (None of this draws random numbers: the draw order of a match is the same with the behaviours on or off, only
## the outcomes of the draws change.)

## Nearest enemy in sight (live, with a line to him) and the commitment timer; starts a break-away when an enemy
## is on top of a soldier who is hurt below his break HP.
func _update_fight(c: Combatant) -> void:
	c.strafe_ok = false
	var nd := INF
	var near: Combatant = null
	for e: Combatant in c.visible:
		if e.alive:
			var d := c.pos.distance_squared_to(e.pos)
			if d < nd:
				nd = d
				near = e
	if near == null:
		c.near_d = INF
		return
	if _f_states:
		c.eng_until = _tick + c.commit_ticks
	c.near_d = sqrt(nd)
	if _f_react:
		_react_check(c, near)
	if _f_health:
		_health_check(c, near)
	if c.near_d < CQ_RANGE and not arena.line_of_sight(c.pos, near.pos):
		c.near_d = INF
		return
	if _f_cq and c.near_d < CQ_RANGE and c.hp < c.cq_break_hp and _tick >= c.break_ready \
			and not (_mode == MODE_KOTH and c.on_point()):
		c.break_until = _tick + CQ_BREAK_TICKS
		c.break_ready = c.break_until + 3 * CQ_BREAK_TICKS
		var away := c.pos - near.pos
		c.break_dir = away.normalized() if away.length_squared() > 1e-6 else Vector2.from_angle(c.steer_bias * 1.3 + c.rank)


## The posture word for the viewer and the telemetry: what the fight looks like for him this tick.
func _label_state(c: Combatant, goal: Vector2) -> void:
	if _f_cq and _tick < c.break_until:
		c.eng = ENG_RETREAT
	elif c.visible.is_empty() and _tick >= c.eng_until:
		c.eng = ENG_ADVANCE
	elif c.in_cover():
		c.eng = ENG_HOLD
	elif goal.distance_squared_to(c.pos) > 0.25:
		c.eng = ENG_REPOSITION if c.posture == POSTURE_BOUND else ENG_ADVANCE
	else:
		c.eng = ENG_ENGAGE


## A short direct step (no path planning): returns false when the spot is not free or not walkable.
func _direct_step(c: Combatant, dir: Vector2, stride: float) -> bool:
	var np := c.pos + dir * stride
	if not _spot_free(c, np) or not arena.walk_clear(c.pos, np):
		return false
	_result.box[c.soldier.id]["distance"] += stride
	c.pos = np
	return true


func _step_rate(c: Combatant) -> float:
	var walk := LivePace.walk_rate(c) if LivePace.on(pilot) else 0.45 + c.stat(Stats.SPEED) / 100.0 * 0.9
	return walk * (1.0 - c.fatigue * 0.3) * weather.slow_at(c.pos) * c.limp


func _sprint_mult(c: Combatant) -> float:   # sprint over walk: dice Endurance and Speed, live his Speed (LivePace)
	return LivePace.sprint_mult(c) if LivePace.on(pilot) else c.sprint


## Side step while fighting: alternating short sidesteps across the line to the threat, kept near where he stood.
func _strafe_step(c: Combatant) -> bool:
	if _tick >= c.strafe_until:
		if c.strafe_on:
			c.strafe_on = false
			c.strafe_until = _tick + maxi(1, roundi(STRAFE_ON_TICKS * (1.0 - c.strafe_duty) / c.strafe_duty))
		else:
			c.strafe_on = true
			c.strafe_until = _tick + STRAFE_ON_TICKS
			c.strafe_dir = -c.strafe_dir
			if c.strafe_anchor == Vector2.INF:
				c.strafe_anchor = c.pos
	if not c.strafe_on or c.threat_pos == Vector2.INF:
		return false
	var u := (c.threat_pos - c.pos).normalized()
	var perp := Vector2(-u.y, u.x)
	if c.strafe_anchor != Vector2.INF and absf((c.pos - c.strafe_anchor).dot(perp)) > STRAFE_LEASH_M \
			and (c.pos - c.strafe_anchor).dot(perp) * c.strafe_dir > 0.0:
		c.strafe_dir = -c.strafe_dir
	var stride := _step_rate(c) * c.strafe_speed
	var dir := perp * c.strafe_dir
	if friendly_lane_owner(c, c.pos + dir * stride) != null or not _direct_step(c, dir, stride):
		c.strafe_dir = -c.strafe_dir
		return false
	c.strafe_tick = _tick
	return true


## Break away from an enemy on top of him: backs off along the line away from him, bending round obstacles.
func _retreat_step(c: Combatant) -> bool:
	var stride := _step_rate(c) * CQ_BREAK_SPEED_MULT * (0.8 + 0.4 * c.curve(c.stat(Stats.AGILITY)))
	for turn in [0.0, 0.6, -0.6, 1.2, -1.2]:
		if _direct_step(c, c.break_dir.rotated(turn), stride):
			return true
	return false


# --- decisions (mood, health and ammo, reaction) ---------------------------------------------------
## (No random numbers anywhere in here.)

## How far each team leads (+) or trails (-) on what decides the game, -1..1, stronger as the game goes on.
func _update_mood() -> void:
	var goal := 1.0
	var sc: Array = [0.0, 0.0]
	match _mode:
		MODE_TDM:
			goal = float(TDM_POINTS_TO_WIN)
			sc = _arena_score
		MODE_KOTH:
			goal = KOTH_HOLD_TO_WIN_S
			sc = _arena_score
		_:
			goal = float(ROUNDS_TO_WIN)
			sc = _game.get("score", [0, 0])
	var progress := clampf(maxf(float(sc[0]), float(sc[1])) / goal, 0.0, 1.0)
	for i in 2:
		mood[i] = clampf((float(sc[i]) - float(sc[1 - i])) / goal * MOOD_SCALE, -1.0, 1.0) * (0.3 + 0.7 * progress)


## First sighting after a quiet spell from outside his facing cone: he is slow to answer (Awareness).
func _react_check(c: Combatant, near: Combatant) -> void:
	var fresh := _tick - c.seen_tick > REACT_QUIET_TICKS
	c.seen_tick = _tick
	if fresh and c.react_delay > 0:
		var to := near.pos - c.pos
		if to.length_squared() > 0.01 and c.facing.dot(to.normalized()) < REACT_CONE_COS:
			c.react_until = _tick + c.react_delay


## Hurt (Composure) or nearly out of ammo (Awareness, Reload) in a fight: fall back to cover and hold there to reload
## before pushing on.
func _health_check(c: Combatant, near: Combatant) -> void:
	if _tick < c.fall_ready or c.cover_spot != Vector2.INF or (_mode == MODE_KOTH and c.on_point()):
		return
	var low := c.ammo_call > 0 and c.mag <= c.ammo_call and c.reload_ticks == 0
	if not (c.hp < c.retreat_hp or low):
		return
	c.fall_ready = _tick + FALLBACK_COOLDOWN
	var spot := arena.find_cover(c.pos, near.pos, FALLBACK_RADIUS, _cover_reserve(c), COVER_RESERVE_M,
		_friendly_lanes(c), LANE_AVOID)
	if spot != Vector2.INF:
		c.cover_spot = spot
		c.peeking = false
		c.phase_end = 0
		c.plan_tick = _tick
		c.hold_until = _tick + FALLBACK_HOLD_TICKS


func is_surprised(c: Combatant) -> bool:
	return _f_react and c.alive and _tick < c.surprise_until


# --- teamwork (focus fire, suppression, leapfrogging, trade) ------------------------------------
## (No random numbers anywhere in here.)

## For the viewer: the enemy squad has called this soldier as its target / fire is keeping his head down.
func is_called(c: Combatant) -> bool:
	return _f_focus and c.alive and call_target[1 - c.team] == c and _tick - _call_tick[1 - c.team] <= CALL_HOLD_TICKS


func is_suppressed(c: Combatant) -> bool:
	return _f_suppress and c.alive and _tick < c.suppressed_until


## The Center calls his own target; anyone else's target becomes the call when there is none (or it has lapsed or died).
func _make_call(c: Combatant, target: Combatant) -> void:
	var cur: Combatant = call_target[c.team]
	var lapsed := cur == null or not cur.alive or _tick - _call_tick[c.team] > CALL_HOLD_TICKS
	if lapsed or (c.role == Scheme.Role.CENTER and cur != target):
		call_target[c.team] = target
	if call_target[c.team] == target:
		_call_tick[c.team] = _tick


## Every burst keeps the target's head down for a few ticks (see SUPPRESS_TICKS).
func _suppress(shooter: Combatant, target: Combatant) -> void:
	var t := SUPPRESS_TICKS * shooter.sup_power * target.sup_resist
	if target.in_cover():
		t *= SUPPRESS_COVER
	if shooter.role == Scheme.Role.FRONTMAN:
		t *= SUPPRESS_FRONTMAN
	target.suppressed_until = maxi(target.suppressed_until, _tick + roundi(t))


## True while a teammate near him is bounding and his patience (Teamwork) has not run out: one covers, the other moves.
func _leap_hold(c: Combatant, allies: Array) -> bool:
	if c.leap_wait >= c.leap_wait_max:
		c.leap_wait = 0
		return false
	var lim := LEAP_RANGE_M * LEAP_RANGE_M
	for a: Combatant in allies:
		if a != c and a.alive and a.posture == POSTURE_BOUND and c.pos.distance_squared_to(a.pos) < lim:
			c.leap_wait += 1
			return true
	c.leap_wait = 0
	return false


## A teammate falls: the others near him turn on the killer (see RETAL_TICKS).
func _trade(killer: Combatant, victim: Combatant, victim_allies: Array) -> void:
	var lim := RETAL_RANGE_M * RETAL_RANGE_M
	for a: Combatant in victim_allies:
		if a == victim or not a.alive or a.pos.distance_squared_to(victim.pos) > lim:
			continue
		a.retal_start = _tick + a.retal_delay
		a.retal_until = _tick + a.retal_delay + a.retal_ticks
		a.retal_pos = killer.pos
		a.retal_target = killer
		a.soldier.add_usage(Stats.TEAMWORK, 0.3)


# --- separation and teammate awareness ----------------------------------------------------
## (All of this is skipped in legacy_movement mode, and none of it draws random numbers.)

## A soldier centred at p would overlap neither a prop, the field edge nor a live soldier (c himself excluded).
## No enemy in sight within SPRINT_CLEAR_M.
func _enemies_clear(c: Combatant) -> bool:
	var lim := SPRINT_CLEAR_M * SPRINT_CLEAR_M
	for e: Combatant in c.visible:
		if e.alive and c.pos.distance_squared_to(e.pos) < lim:
			return false
	return true


func _spot_free(c: Combatant, p: Vector2) -> bool:
	if arena.blocked(p):
		return false
	for o: Combatant in _everyone:
		if o != c and o.alive and o.pos.distance_squared_to(p) < SEPARATION_M * SEPARATION_M:
			return false
	return true


## Steers a mover around teammates ahead of him (personal space): a bend away from the side the teammate is on.
## Ties (dead ahead) go to c.steer_bias, so the two of a head-on pair pass on opposite sides.
func _steer(c: Combatant, allies: Array, dir: Vector2, dist_to_wp: float) -> Vector2:
	if dist_to_wp < 1.0:
		return dir
	var perp := Vector2(-dir.y, dir.x)
	var out := dir
	for a: Combatant in allies:
		if a == c or not a.alive:
			continue
		var rel := a.pos - c.pos
		var ahead := rel.dot(dir)
		if ahead <= 0.0 or ahead > STEER_RANGE:
			continue
		var lat := dir.cross(rel)
		if absf(lat) >= STEER_SPACE:
			continue
		var side := -signf(lat) if absf(lat) > 0.15 else c.steer_bias
		out += perp * side * (1.0 - ahead / STEER_RANGE) * (1.0 - absf(lat) / STEER_SPACE) * 2.0
	return out.normalized()


## Firing lanes of c's engaging teammates: [from, to] segments from the shooter to his target. Engaging = aimed at
## a living enemy within the last two ticks while not ducked.
func _friendly_lanes(c: Combatant) -> Array:
	var out: Array = []
	for a: Combatant in squads[c.team]:
		if a != c and a.alive and a.lane_target != null and a.lane_target.alive and _tick - a.lane_tick <= 1:
			out.append([a.pos, a.lane_target.pos])
	return out


## The teammate of c whose firing lane contains point p (null if none). Public: the tests count crossings with it.
func friendly_lane_owner(c: Combatant, p: Vector2, half := LANE_HALF) -> Combatant:
	for a: Combatant in squads[c.team]:
		if a != c and a.alive and a.lane_target != null and a.lane_target.alive and _tick - a.lane_tick <= 1:
			if Geometry2D.get_closest_point_to_segment(p, a.pos, a.lane_target.pos).distance_to(p) < half:
				return a
	return null


func _lane_dist(p: Vector2, lanes: Array) -> float:
	var best := INF
	for l: Array in lanes:
		best = minf(best, Geometry2D.get_closest_point_to_segment(p, l[0], l[1]).distance_to(p))
	return best


## Index of the first lane a step from..to comes within LANE_AVOID of, or -1.
func _first_hit_lane(from: Vector2, to: Vector2, lanes: Array) -> int:
	for i in lanes.size():
		var l: Array = lanes[i]
		var pts := Geometry2D.get_closest_points_between_segments(from, to, l[0], l[1])
		if pts[0].distance_to(pts[1]) < LANE_AVOID:
			return i
	return -1


## The goal he actually walks to: a forced detour first (sidestep, back-off), then a step out of a teammate's
## firing lane he is standing in, then the wanted goal moved clear of any lane it sits in.
func _adjust_goal(c: Combatant, allies: Array, goal: Vector2) -> Vector2:
	if _tick <= c.nudge_until and c.nudge_pos != Vector2.INF:
		if c.pos.distance_squared_to(c.nudge_pos) > 0.09:
			return c.nudge_pos
		c.nudge_until = -1
	if _tick < c.lane_ignore_until:
		return goal
	var lanes := _friendly_lanes(c)
	if lanes.is_empty():
		return goal
	for l: Array in lanes:
		var q := Geometry2D.get_closest_point_to_segment(c.pos, l[0], l[1])
		if q.distance_to(c.pos) < LANE_HALF:
			var exit := _lane_exit(c, c.pos, q, l, goal)
			if exit != Vector2.INF:
				return exit
	var out := goal
	for l: Array in lanes:
		var q := Geometry2D.get_closest_point_to_segment(out, l[0], l[1])
		if q.distance_to(out) >= LANE_AVOID:
			continue
		var cand := _lane_exit(c, out, q, l, out)
		if cand != Vector2.INF and not arena.blocked(cand):
			out = cand
	return out


## A point just outside lane `l` (nearest point on it `q`) from p: on the side `toward` (where he is headed) lies on
## if that is clear-cut, else the side p is on, else the other side; INF if neither is free. Going out on the side
## he is headed for means he walks on instead of backing out and coming straight back.
func _lane_exit(c: Combatant, p: Vector2, q: Vector2, l: Array, toward: Vector2) -> Vector2:
	var ld: Vector2 = (l[1] - l[0]).normalized()
	var perp := Vector2(-ld.y, ld.x)
	var side := 0.0
	if absf(perp.dot(toward - q)) > 0.3:
		side = signf(perp.dot(toward - q))
	elif absf(perp.dot(p - q)) >= 0.05:
		side = signf(perp.dot(p - q))
	else:
		side = signf(perp.dot(c.pos - q))
	if side == 0.0:
		side = c.steer_bias
	for sgn in [side, -side]:
		var cand: Vector2 = q + perp * sgn * (LANE_AVOID + 0.15)
		if _spot_free(c, cand):
			return cand
	return Vector2.INF


## Do not walk into a teammate's line of fire: a step that would enter an engaging teammate's lane is bent around
## it (or behind the shooter) when that still makes progress, else he waits. Patience runs out by role, then he
## crosses (and ignores lanes while he does), so it never stalls a push or a hill capture.
func _lane_gate(c: Combatant, _allies: Array, np: Vector2, stride: float) -> Vector2:
	if _tick < c.lane_ignore_until or np == c.pos:
		return np
	var lanes := _friendly_lanes(c)
	if lanes.is_empty() or _lane_dist(c.pos, lanes) < LANE_AVOID:
		c.lane_wait = maxf(0.0, c.lane_wait - 1.0)
		return np
	var hit := _first_hit_lane(c.pos, np, lanes)
	if hit < 0:
		c.lane_wait = maxf(0.0, c.lane_wait - 1.0)
		return np
	var patience: float = 3.0 if c.goes_point else float(LANE_PATIENCE[c.role])
	c.lane_wait += 1.0
	if c.lane_wait > patience:
		c.lane_wait = 0.0
		c.lane_ignore_until = _tick + LANE_IGNORE_TICKS
		return np
	var dir := (np - c.pos).normalized()
	var l: Array = lanes[hit]
	var ld: Vector2 = (l[1] - l[0]).normalized()
	var behind: Vector2 = (l[0] - ld * 1.6 - c.pos).normalized()
	var base_d := c.pos.distance_to(c.waypoint)
	var best := Vector2.INF
	var best_d := INF
	for v: Vector2 in [dir.rotated(0.785), dir.rotated(-0.785), behind, dir.rotated(1.571), dir.rotated(-1.571)]:
		var cp := c.pos + v * stride
		if arena.blocked(cp) or _first_hit_lane(c.pos, cp, lanes) >= 0 or not arena.walk_clear(c.pos, cp):
			continue
		var rem := cp.distance_to(c.waypoint)
		if rem > base_d + stride * 0.5 or rem >= best_d:
			continue
		best = cp
		best_d = rem
	if best != Vector2.INF:
		c.lane_wait -= 0.5
		return best
	return c.pos


## Keeps the step legal against every live soldier: a step that would end within SEPARATION_M of one is pushed out
## to the minimum distance (a slide around him), clipped to the stride; if that gets nowhere and the blocker is a
## teammate not sitting on the goal, he slides sideways round him; failing all that he holds. Nothing is ever pushed
## (only the mover's own step is changed), so positions stay legal given that they started legal.
func _separate(c: Combatant, np: Vector2, stride: float, goal: Vector2) -> Vector2:
	c.jam_with = null
	var p := np
	var touched := false
	for _i in 3:
		var hit := false
		for o: Combatant in _everyone:
			if o == c or not o.alive:
				continue
			var off := p - o.pos
			var d2 := off.length_squared()
			if d2 >= SEPARATION_M * SEPARATION_M:
				continue
			var n := off / sqrt(d2) if d2 > 1e-6 else (c.pos - o.pos).normalized()
			if n == Vector2.ZERO:
				n = Vector2.RIGHT
			p = o.pos + n * (SEPARATION_M + 0.01)
			c.jam_with = o
			hit = true
		if not hit:
			break
		touched = true
	if not touched:
		return np
	var step := p - c.pos
	if step.length() > stride + 0.01:
		p = c.pos + step.normalized() * stride
		step = p - c.pos
	if step.length() >= 0.05 and _spot_free(c, p):
		return p
	var o := c.jam_with
	if o != null and o.team == c.team and o.pos.distance_squared_to(goal) > 2.25:
		var n := (c.pos - o.pos).normalized()
		var tan := Vector2(-n.y, n.x)
		if tan.dot(c.waypoint - c.pos) < 0.0:
			tan = -tan
		for t: Vector2 in [tan, -tan]:
			var cp := c.pos + t * stride * 0.9
			if _spot_free(c, cp) and arena.walk_clear(c.pos, cp):
				return cp
	return c.pos


## Deadlock breaker: held up by the same soldier for JAM_TICKS (a lower-priority soldier first, the other after
## twice as long) he sidesteps, and the lower-priority one backs off. A teammate who keeps being in the way and
## is not moving is asked to step aside too.
func _track_jam(c: Combatant, np: Vector2, stride: float, dir: Vector2) -> void:
	var o := c.jam_with
	if o == null:
		c.jam_ticks = 0
		if _tick % 20 == 0:
			c.jam_count = maxi(0, c.jam_count - 1)
		return
	if c.pos.distance_to(np) < stride * 0.5:
		c.jam_ticks += 1
	else:
		c.jam_ticks = maxi(0, c.jam_ticks - 1)
	var yields := c.rank > o.rank
	if c.jam_ticks < (JAM_TICKS if yields else JAM_TICKS * 2):
		return
	c.jam_ticks = 0
	c.jam_count += 1
	var away := (c.pos - o.pos).normalized()
	if away == Vector2.ZERO:
		away = -dir
	var side := Vector2(-dir.y, dir.x) * c.steer_bias
	var cands: Array[Vector2] = []
	if yields:
		cands = [c.pos + side * JAM_SIDESTEP_M + away, c.pos - side * JAM_SIDESTEP_M + away, c.pos + away * 3.0]
	else:
		cands = [c.pos + side * JAM_SIDESTEP_M * 0.6, c.pos - side * JAM_SIDESTEP_M * 0.6]
	_set_nudge(c, cands)
	if c.jam_count >= 2 and o.team == c.team and _tick > o.nudge_until:
		var out := (o.pos - c.pos).normalized()
		var perp := Vector2(-out.y, out.x)
		_set_nudge(o, [o.pos + perp * 1.6, o.pos - perp * 1.6])


func _set_nudge(c: Combatant, cands: Array[Vector2]) -> void:
	for p in cands:
		if _spot_free(c, p) and arena.walk_clear(c.pos, p):
			c.nudge_pos = p
			c.nudge_until = _tick + NUDGE_TICKS
			return


## A teammate (not c) whose body is within LANE_HALF of the line from c to `to`, or null: shooting would be through him.
func _blocking_ally(c: Combatant, allies: Array, to: Vector2) -> Combatant:
	for a: Combatant in allies:
		if a == c or not a.alive:
			continue
		if Geometry2D.get_closest_point_to_segment(a.pos, c.pos, to).distance_squared_to(a.pos) < LANE_HALF * LANE_HALF:
			return a
	return null


## Positions a soldier may not take cover at: near any other live soldier or a teammate's cover spot.
func _cover_reserve(c: Combatant) -> Array:
	var res: Array = []
	for o: Combatant in _everyone:
		if o != c and o.alive:
			res.append(o.pos)
			if o.team == c.team and o.cover_spot != Vector2.INF:
				res.append(o.cover_spot)
	return res


## Shot at: he now knows where the shooter is, and an aware soldier gets down behind the nearest cover.
func _seek_cover(c: Combatant, shooter: Combatant) -> void:
	if not c.alive or (_mode == MODE_KOTH and c.goes_point and ArenaMap.HILL.grow(2.0).has_point(c.pos)):
		return
	c.threat_pos = shooter.pos
	c.threat_tick = _tick
	if c.cover_spot != Vector2.INF or (not legacy_combat and _tick < c.cover_lock_until):
		return
	var seek := 0.15 + c.stat(Stats.AWARENESS) / 100.0 * 0.6
	if _f_suppress and _tick < c.suppressed_until:
		seek = minf(1.0, seek * SUPPRESS_SEEK_MULT)
	if _rng.randf() > seek:
		return
	var spot: Vector2
	if legacy_movement:
		spot = arena.find_cover(c.pos, shooter.pos, COVER_SEARCH_RADIUS)
	else:
		spot = arena.find_cover(c.pos, shooter.pos, COVER_SEARCH_RADIUS, _cover_reserve(c), COVER_RESERVE_M,
			_friendly_lanes(c), LANE_AVOID)
	if spot != Vector2.INF:
		c.cover_spot = spot
		c.peeking = false
		c.phase_end = 0
		c.plan_tick = _tick


# --- shooting ----------------------------------------------------------------------

func _advance_state(c: Combatant) -> void:
	if not stamina_v2 and _tires():
		c.fatigue = minf(1.0, c.fatigue + 0.006 * maxf(0.0, 1.0 - c.stat(Stats.ENDURANCE) / 110.0))
	if c.role == Scheme.Role.FLEX and c.flank_progress < 1.0:
		# Speed covers ground; awareness picks the right flank route.
		c.flank_progress += 0.016 + c.stat(Stats.SPEED) * 0.0004 + c.stat(Stats.AWARENESS) * 0.0001
		if c.flank_progress >= 1.0:
			c.soldier.add_usage(Stats.SPEED, 1.0)
			if _mode == MODE_SUDDEN_DEATH:
				_result.events.append("%s %s lands the flank." % [_stamp(), _name(c)])
	if c.reload_ticks > 0:
		c.reload_ticks -= 1
		if c.reload_ticks == 0:
			c.mag = mag_size()
			c.fresh = true


func _act(c: Combatant, allies: Array, enemies: Array) -> void:
	if _f_zones and c.in_zone():
		# Inside a spawn zone nobody fires out.
		c.target = null
		return
	var target := _pick_target(c, allies)
	c.target = target
	if target == null:
		if not legacy_combat:
			c.no_shot_ticks = c.no_shot_ticks + 1 if not c.visible.is_empty() else 0
		return
	c.no_shot_ticks = 0
	if _f_react:
		var to_target := target.pos - c.pos
		if to_target.length_squared() > 0.01:
			c.facing = to_target.normalized()
	if legacy_movement:
		# Only bookkeeping (so lane crossings can be measured against the old movement); it changes nothing.
		if not c.ducked():
			c.lane_target = target
			c.lane_tick = _tick
	else:
		# Teammates in the line of fire: shoot another enemy with a clear line, or hold fire (and sidestep if it
		# lasts). While he aims he makes a firing lane the teammates keep out of.
		var blocker := _blocking_ally(c, allies, target.pos)
		if blocker != null:
			var alt: Combatant = null
			var alt_d := INF
			for e: Combatant in c.visible:
				if e != target and e.alive and not e.spawn_safe() and arena.line_of_sight(c.pos, e.pos) \
						and _blocking_ally(c, allies, e.pos) == null and c.pos.distance_squared_to(e.pos) < alt_d:
					alt = e
					alt_d = c.pos.distance_squared_to(e.pos)
			if alt == null:
				c.shot_blocked += 1
				if not c.ducked():
					c.lane_target = target
					c.lane_tick = _tick
					if c.shot_blocked >= SHOT_SIDESTEP_TICKS and c.nudge_until < _tick:
						var u := (target.pos - c.pos).normalized()
						var side := -signf(u.cross(blocker.pos - c.pos))
						if side == 0.0:
							side = c.steer_bias
						var perp := Vector2(-u.y, u.x) * side
						_set_nudge(c, [c.pos + perp * 1.4, c.pos - perp * 1.4])
				return
			target = alt
			c.target = alt
		c.shot_blocked = 0
		if not c.ducked():
			c.lane_target = target
			c.lane_tick = _tick
	if c.ducked():
		return  # head down behind cover until the next peek
	if _f_focus:
		_make_call(c, target)
	var dist := c.pos.distance_to(target.pos)
	var band := _band(dist)

	c.soldier.add_usage(Stats.AWARENESS, 0.1)
	if not (pilot.may_fire(c, target, dist) if pilot != null and pilot.is_live() else _rng.randf() <= dice_shot_chance(c, target, dist)):
		return

	_fire(c, allies, enemies, target, band, dist)
	if c.mag <= 0:
		_start_reload(c)


## The chance per tick (unclamped) that a soldier standing as he is now gets a burst off at `target` `dist` metres away.
## Getting a shot off: shooter awareness vs target agility (harder to pin down).
func _engage(c: Combatant, target: Combatant, dist: float) -> float:
	var band := _band(dist)
	var engage := BASE_ENGAGE * (1.0 + c.behaviour("engage_mod")) \
		* (1.0 + (c.stat(Stats.AWARENESS) - 60.0) * 0.006 - (target.stat(Stats.AGILITY) - 60.0) * 0.004)
	if c.in_cover() or (_f_rate and c.pos.distance_squared_to(c.prev_pos) < 0.01):
		# Standing still to aim (in cover, or planted in the open when the fight behaviours are on) fires faster than on the move.
		engage *= PEEK_ENGAGE_MULT
	if band == &"long":
		engage *= LONG_RANGE_ENGAGE_MULT
	if _f_rate:
		engage *= RATE_BASE_MULT * c.rate_mult
		if band == &"long":
			engage *= FAR_RATE_MULT
		if dist < CLOSE_FADE_M:
			engage *= 1.0 + (CLOSE_RANGE_MULT - 1.0) * c.close_gain * (1.0 - smoothstep(0.0, CLOSE_FADE_M, dist))
		if dist < REACT_RANGE:
			engage = maxf(engage, c.react_floor)
	if _f_suppress and _tick < c.suppressed_until:
		engage *= SUPPRESS_FIRE_MULT
	if _f_react and (_tick < c.react_until or _tick < c.surprise_until):
		engage *= REACT_FIRE_MULT
	return engage


## The fire-rate model shared with the career's FpsFight (parity-tested); the dice roll uses dice_shot_chance.
func shot_chance(c: Combatant, target: Combatant, dist: float) -> float:
	return clampf(_engage(c, target, dist), 0.01, 0.90)


## shot_chance with the Phase 9 dice calibration (DICE_ENGAGE_MULT etc.) applied: what the dice sim actually rolls.
func dice_shot_chance(c: Combatant, target: Combatant, dist: float) -> float:
	var engage := _engage(c, target, dist)
	if not legacy_combat:
		engage *= DICE_ENGAGE_MULT * DICE_MODE_ENGAGE[_mode] * _dice_tilt(DICE_TILT_FIRE, c)
	return clampf(engage, 0.01, 0.90)


## Starts a reload, in ticks (Reload already includes weather and fatigue; live fire's own range: LivePace).
func _start_reload(c: Combatant) -> void:
	var base := LivePace.RELOAD_BASE_S if LivePace.on(pilot) else LEGACY_RELOAD_BASE_S if legacy_combat else RELOAD_BASE_S
	var per := LivePace.RELOAD_STAT_S if LivePace.on(pilot) else LEGACY_RELOAD_STAT_S if legacy_combat else RELOAD_STAT_S
	c.reload_ticks = maxi(1, ceili((base - c.stat(Stats.RELOAD) * per) \
		* (1.0 - Abilities.RELOAD_CUT[c.ab(&"quick_hands")]) / TICK_SECONDS))
	c.soldier.add_usage(Stats.RELOAD, 1.0)
	_emit({"t": "reload", "id": c.soldier.id, "ticks": c.reload_ticks, "mag": c.mag})


## Reloading at sensible times: with at most LOW_MAG rounds left, as soon as he is ducked, in cover or out of
## contact (never mid-duel in the open, and when two teammates are already reloading in a fight he fires his
## last burst first); with at most two bursts left and a quiet spell, a top-up.
func _tactical_reload(c: Combatant, allies: Array) -> void:
	if legacy_combat or c.reload_ticks > 0 or c.mag >= mag_size() or c.mag <= 0:
		return
	var in_contact := not c.visible.is_empty()
	var quiet := _tick - c.last_contact_tick
	var go := false
	if c.mag <= (maxi(LOW_MAG, c.ammo_call) if _f_health else LOW_MAG):
		if in_contact:
			var busy := 0
			for a: Combatant in allies:
				if a != c and a.alive and a.reload_ticks > 0:
					busy += 1
			go = (c.ducked() or c.in_cover()) and busy < 2
			if go and c.in_cover():
				c.peeking = false
				c.phase_end = _tick + 1
		else:
			go = true
	elif c.mag <= ROUNDS_PER_BURST * 2:
		go = not in_contact and quiet >= QUIET_RELOAD_TICKS
	if go:
		_start_reload(c)


## Picks among the enemies in sight; null if none.
func _pick_target(c: Combatant, allies: Array) -> Combatant:
	if c.visible.is_empty():
		return null
	var focus := c.stat(Stats.TEAMWORK) / 100.0
	var awareness := c.stat(Stats.AWARENESS) / 100.0
	var candidates: Array = []
	var weights: Array[float] = []
	for e: Combatant in c.visible:
		if not e.alive or e.spawn_safe():
			continue
		# `visible` is refreshed every VISION_EVERY ticks: a target who has stepped behind a wall since is dropped.
		if not legacy_combat and not arena.line_of_sight(c.pos, e.pos):
			continue
		var w := e.behaviour("exposure")
		# Aware soldiers finish off wounded enemies.
		w *= 1.0 + (1.0 - e.hp / 100.0) * awareness
		if _f_cq and c.pos.distance_squared_to(e.pos) < CQ_RANGE * CQ_RANGE:
			w *= c.cq_target  # an enemy on top of him is the one to deal with
		# Good teammates focus fire with allies.
		for a: Combatant in allies:
			if a != c and a.alive and a.target == e:
				w *= 1.0 + focus * 0.5
		if _f_focus:
			if e == call_target[c.team] and _tick - _call_tick[c.team] <= CALL_HOLD_TICKS:
				w *= 1.0 + CALL_GAIN * c.focus * c.spot
			w *= 1.0 + WOUNDED_GAIN * (1.0 - e.hp / 100.0) * c.focus
		if _f_trade and e == c.retal_target and _tick < c.retal_until and _tick >= c.retal_start:
			w *= RETAL_GAIN
		# Whoever stands on the hill draws fire.
		if _mode == MODE_KOTH and e.on_point():
			w *= 1.5
		candidates.append(e)
		weights.append(w)
	if candidates.is_empty():
		return null
	return candidates[_weighted_index(weights)]


func _fire(c: Combatant, allies: Array, enemies: Array, target: Combatant, band: StringName, dist: float) -> void:
	if not legacy_combat:
		if c.reload_ticks > 0 or c.mag <= 0:
			ammo_violations += 1
			return
		# Last look before the trigger: nothing is fired through a wall (everything in a burst resolves at this one
		# position, so one check covers every bullet).
		if not arena.line_of_sight(c.pos, target.pos):
			return
	var shots := mini(LEGACY_BURST if legacy_combat else ROUNDS_PER_BURST, c.mag)
	var bullet_scale := 1.0 if legacy_combat else BULLET_DAMAGE_SCALE
	c.mag -= shots
	var fresh := c.fresh
	c.fresh = false
	target.pinned_tick = _tick
	var acc_stat: StringName = RANGE_STAT[band]
	var box: Dictionary = _result.box[c.soldier.id]
	box["shots"] += shots
	box["bursts"] += 1
	box["fire_dist"] += dist
	if not c.engaged:
		c.engaged = true
		box["first_shot_s"] += (_tick - c.spawn_tick) * TICK_SECONDS
		box["first_shot_n"] += 1
	c.soldier.add_usage(acc_stat, shots * 0.5)

	var covered := arena.through_cover(c.pos, target.pos)
	var p := _burst_hit_chance(c, target, allies, enemies, band, fresh, acc_stat, covered)

	# Follow-up bullets: grouping consistency plus strength for recoil control.
	var follow_mult := (0.55 + c.stat(Stats.GROUPING) / 200.0 + c.stat(Stats.STRENGTH) / 400.0) * (1.0 + Abilities.POWER[c.ab(&"suppressor")])
	var p_follow := clampf(p * follow_mult, 0.02, 0.95)
	if shots > 1:
		c.soldier.add_usage(Stats.GROUPING, (shots - 1) * 0.3)
		c.soldier.add_usage(Stats.STRENGTH, 0.1)

	var hits := 0
	var any_headshot := false
	var killed := false
	var target_pos := target.pos
	# PLAY's live fire: the rounds fly in the 3D match (MatchPilot.queue_volley) instead of these dice.
	var live := pilot != null and pilot.queue_volley(c, target, shots, p, p_follow, covered)
	var d_hit: float = 1.0 if legacy_combat else DICE_BAND_HIT[band] * DICE_MODE_HIT[_mode] \
			* _dice_tilt(DICE_TILT_HIT, c) / _dice_tilt(DICE_TILT_DODGE, target)
	var d_dmg := 1.0 if legacy_combat else DICE_DAMAGE_MULT
	var d_head := 1.0 if legacy_combat else DICE_HEAD_MULT * _dice_tilt(DICE_TILT_HEAD, c)
	var head_dmg := 2.2 if legacy_combat else DICE_HEAD_DMG
	for i in (0 if live else shots):
		if not target.alive:
			break
		var hit_p := (p if i == 0 else p_follow) * d_hit
		if _rng.randf() > hit_p:
			target.soldier.add_usage(Stats.AGILITY, 0.15)
			continue
		hits += 1
		box["hits"] += 1
		var dmg := _rng.randf_range(22.0, 30.0) * bullet_scale * d_dmg
		var headshot := _rng.randf() < (0.06 + c.stat(Stats.GROUPING) * 0.0008 + Abilities.HEADSHOT[c.ab(&"headhunter")]) * bullet_scale * d_head
		if headshot:
			dmg *= head_dmg
			box["headshots"] += 1
			any_headshot = true
		killed = MatchHits.land(self, c, target, allies, enemies, band, dist, dmg, headshot)
	if record:
		_emit_shot(c, target, target_pos, shots, hits, killed, any_headshot, covered)
	if not killed:
		if _f_suppress:
			_suppress(c, target)
		if _f_react and _tick >= target.surprise_until and not target.visible.has(c):
			# Hit from a side he could not see: he is caught out for a moment and turns toward it.
			target.surprise_until = _tick + target.surprise_ticks
			target.facing = (c.pos - target.pos).normalized()
		_seek_cover(target, c)


## Dice calibration: one DICE_TILT_* dict's factor for `c`'s ratings (1.0 when the dict is empty).
func _dice_tilt(tilt: Dictionary, c: Combatant) -> float:
	var m := 1.0
	for s: StringName in tilt:
		m *= 1.0 + float(tilt[s]) * (c.stat(s) - 60.0) / 100.0
	return maxf(0.1, m)


## A burst's first-bullet hit chance: shooter, target, ranges, movement, cover, mode and ability modifiers (draws no random numbers; it
## does tire the shooter on the move and credit his usage). `covered` = the shot passes through cover.
func _burst_hit_chance(c: Combatant, target: Combatant, allies: Array, enemies: Array, band: StringName, fresh: bool, acc_stat: StringName, covered: bool) -> float:
	var p: float = RANGE_BASE_HIT[band] * (0.35 + c.stat(acc_stat) / 100.0 * 0.75)
	if Scheme.ROLE_BEHAVIOUR[c.role]["preferred_range"] == band:
		p *= 1.12
	if c.flanked():
		p *= FLANK_ACC_MULT
	p *= 1.0 - c.fatigue * 0.4 * (1.0 - Abilities.FRAC[c.ab(&"marathoner")])
	p *= 1.0 + _scheme_edge[c.team][1 if _mode == MODE_KOTH else 0]
	# Sway: aim steadiness when firing on the move, tired or at long range (neutral at 60).
	var unsteady := c.fatigue * 0.3
	var moving := c.pos.distance_squared_to(c.prev_pos) > 0.01
	if stamina_v2 and moving and _tires():
		c.fatigue = minf(1.0, c.fatigue + ST_FIRE_MOVE * maxf(0.0, 1.0 - c.stat(Stats.ENDURANCE) / 110.0))
	if moving:
		unsteady += 0.25 * (1.0 - Abilities.FRAC[c.ab(&"run_and_gun")])
	if band == &"long":
		unsteady += 0.2 * (1.0 - Abilities.FRAC[c.ab(&"marksman")])
	if unsteady > 0.0:
		p *= 1.0 + unsteady * (c.stat(Stats.SWAY) - 60.0) / 100.0
		c.soldier.add_usage(Stats.SWAY, unsteady)
	if _f_states and not moving and (c.eng == ENG_ENGAGE or c.eng == ENG_HOLD):
		# Planted and aiming (in cover or standing his ground): steadier than the move, more so with Sway.
		p *= 1.0 + PLANT_ACC_BONUS * (0.6 + 0.8 * c.curve(c.stat(Stats.SWAY)))
	var outnumbered := _alive_count(allies) < _alive_count(enemies)
	var composure_scale := 200.0 if outnumbered else 600.0
	p *= 1.0 + (c.stat(Stats.COMPOSURE) - 60.0) / composure_scale
	if outnumbered:
		c.soldier.add_usage(Stats.COMPOSURE, 0.3)
	p *= 1.0 + (_avg_stat(allies, Stats.TEAMWORK) - 60.0) / 500.0
	# A target slogging through a rain or snow patch dodges worse.
	var agility := target.stat(Stats.AGILITY) * weather.slow_at(target.pos)
	p *= 1.0 - agility / 100.0 * 0.15 * (1.0 - target.fatigue * 0.5)
	# A target mid-strafe is harder to hit.
	if _tick - target.strafe_tick <= 1:
		p *= 1.0 - STRAFE_DODGE * clampf(target.stat(Stats.AGILITY) / 100.0, 0.2, 1.0)
	# Fast movers are harder to track.
	p *= 1.0 - (target.stat(Stats.SPEED) - 60.0) * 0.0015
	# Caught mid-reload: target can't return fire or dodge as well.
	if target.reload_ticks > 0:
		p *= 1.25
	if covered:
		p *= COVER_HIT_MULT
	# Hugging cover is worth more than just having a crate in the way: ducked is hard to hit, peeking less so.
	if target.in_cover():
		p *= PEEKING_HIT_MULT if target.peeking else DUCKED_HIT_MULT
	if _mode == MODE_KOTH:
		if c.on_point():
			# Holding the hill: set angles and cover.
			p *= 1.0 + (c.stat(Stats.ANCHOR) - 60.0) / 120.0
			c.soldier.add_usage(Stats.ANCHOR, 0.2)
		elif c.goes_point and target.on_point():
			# Clearing the hill on the push.
			p *= 1.0 + (c.stat(Stats.BREACH) - 60.0) / 120.0
			c.soldier.add_usage(Stats.BREACH, 0.2)
	p *= _ability_hit_mult(c, target, allies, enemies, band, fresh)
	p = clampf(p, 0.02, 0.95)
	return p


## The "shot" replay event for one burst (record mode only).
func _emit_shot(c: Combatant, target: Combatant, target_pos: Vector2, shots: int, hits: int, killed: bool, any_headshot: bool, covered: bool) -> void:
	var res := "MISS"
	if killed:
		res = "KILL"
	elif any_headshot:
		res = "HEADSHOT"
	elif hits > 0:
		res = "HIT" if hits == 1 else "HIT x%d" % hits
	_emit({"t": "shot", "id": c.soldier.id, "team": c.team, "from": c.pos, "to": target_pos,
		"target": target.soldier.id, "result": res, "shots": shots, "hits": hits, "cover": covered,
		"end": arena.sight_end(c.pos, target_pos), "ammo": c.mag})


## Ability effects on one burst's first-bullet hit chance (issue #124): the shooter's situational bonuses,
## capped at Abilities.HIT_CAP, times the target's situational cuts, floored at Abilities.GUARD_CAP.
## No random rolls, and 1.0 when nobody involved has an active ability.
func _ability_hit_mult(c: Combatant, target: Combatant, allies: Array, enemies: Array, band: StringName, fresh: bool) -> float:
	if not Abilities.effects_enabled:
		return 1.0
	var up := 1.0
	if band != &"long":
		up *= 1.0 + Abilities.POWER[c.ab(&"frontline_warrior")]
	else:
		up *= 1.0 + Abilities.POWER[c.ab(&"marksman")]
	if _tick - c.spawn_tick <= OPENING_TICKS:
		up *= 1.0 + Abilities.POWER[c.ab(&"opening_strike")]
	if fresh:
		up *= 1.0 + Abilities.POWER[c.ab(&"gunslinger")] * 1.5
	if c.flanked():
		up *= 1.0 + Abilities.POWER[c.ab(&"flanker")]
	if _alive_count(allies) < _alive_count(enemies):
		up *= 1.0 + Abilities.POWER[c.ab(&"clutch")] * 1.5
	if _mode == MODE_KOTH:
		if c.on_point():
			up *= 1.0 + Abilities.POWER[c.ab(&"king_of_the_hill")]
		elif c.goes_point and target.on_point():
			up *= 1.0 + Abilities.POWER[c.ab(&"hill_breaker")]
		if _tick - _hill_lost_tick[c.team] <= RETAKE_TICKS:
			up *= 1.0 + Abilities.POWER[c.ab(&"retaker")]
	if _late():
		up *= 1.0 + Abilities.POWER[c.ab(&"closer")]
	var leader := c.ab(&"field_general")
	var backed := false
	var saves := false
	for a: Combatant in allies:
		if a == c or not a.alive:
			continue
		leader = maxi(leader, a.ab(&"field_general"))
		if a.target == target:
			backed = true
		if a.endangered_by == target and _tick - a.endangered_tick <= SAVE_WINDOW_TICKS:
			saves = true
	up *= 1.0 + Abilities.POWER[leader] * 0.4
	if backed:
		up *= 1.0 + Abilities.POWER[c.ab(&"crossfire_partner")]
	if saves:
		up *= 1.0 + Abilities.POWER[c.ab(&"guardian_angel")]
	var guard := 1.0
	if target.pos.distance_squared_to(target.prev_pos) > 0.01:
		guard *= 1.0 - Abilities.GUARD[target.ab(&"ghost")]
	if target.in_cover():
		guard *= 1.0 - Abilities.GUARD[target.ab(&"cover_specialist")]
	var sense := target.ab(&"sixth_sense")
	if sense > 0:
		# Caught mid-reload costs him less, and a flanker's bonus mostly cancels out.
		if target.reload_ticks > 0:
			guard *= 1.0 - 0.2 * Abilities.FRAC[sense]
		if c.flanked():
			guard *= 1.0 - (FLANK_ACC_MULT - 1.0) * Abilities.FRAC[sense]
	if c.flanked():
		guard *= 1.0 - Abilities.GUARD[target.ab(&"flanker")] * 0.7
	return clampf(up, 1.0, Abilities.HIT_CAP) * clampf(guard, Abilities.GUARD_CAP, 1.0)


## A game is "late" once the leader has LATE_SHARE of what wins it; sudden death always counts.
func _late() -> bool:
	match _mode:
		MODE_TDM:
			return maxf(_arena_score[0], _arena_score[1]) >= TDM_POINTS_TO_WIN * LATE_SHARE
		MODE_KOTH:
			return maxf(_arena_score[0], _arena_score[1]) >= KOTH_HOLD_TO_WIN_S * LATE_SHARE
	return true


func _kill(killer: Combatant, victim: Combatant, killer_allies: Array, victim_allies: Array,
		band: StringName, dist: float, headshot: bool) -> void:
	_last_kill_tick = _tick
	if _f_trade:
		_trade(killer, victim, victim_allies)
	victim.alive = false
	victim.hp = 0.0
	if stamina_v2 and _tires():
		victim.fatigue = minf(1.0, victim.fatigue + ST_DEATH * maxf(0.0, 1.0 - victim.stat(Stats.ENDURANCE) / 110.0))
	_result.box[killer.soldier.id]["kills"] += 1
	_result.box[victim.soldier.id]["deaths"] += 1
	_result.box[killer.soldier.id]["kills_%s" % band] += 1
	_result.box[killer.soldier.id]["kill_dist"] += dist
	if _opening_open:
		_opening_open = false
		_result.box[killer.soldier.id]["opening_kills"] += 1
	var saved: Array[String] = []
	for a: Combatant in killer_allies:
		if a != killer and a.alive and a.endangered_by == victim and _tick - a.endangered_tick <= SAVE_WINDOW_TICKS:
			a.endangered_by = null
			saved.append(a.soldier.tag())
	if not saved.is_empty():
		_result.box[killer.soldier.id]["saves"] += saved.size()
	var assisters: Array[String] = []
	for a: Combatant in killer_allies:
		if a != killer and a.damage_to.get(victim.soldier.id, 0.0) >= 20.0:
			_result.box[a.soldier.id]["assists"] += 1
			a.soldier.add_usage(Stats.TEAMWORK, 1.0)
			assisters.append(a.soldier.tag())
	var line := "%s %s %s %s at %dm (%s)" % [
		_stamp(), _name(killer), "HEADSHOT" if headshot else "killed", _name(victim), roundi(dist), band]
	if not assisters.is_empty():
		line += " — assist: " + ", ".join(assisters)
	if not saved.is_empty():
		line += " — SAVE: " + ", ".join(saved)
	var wipe := false
	if _mode != MODE_SUDDEN_DEATH:
		if _mode == MODE_TDM:
			_arena_score[killer.team] += 1.0
		if _alive_count(victim_allies) == 0:
			wipe = true
			_result.box[killer.soldier.id]["wipes"] += 1
			line += " — TEAM WIPE"
			if _mode == MODE_TDM:
				_arena_score[killer.team] += TDM_WIPE_BONUS
				line += " (+%d)" % TDM_WIPE_BONUS
		if _mode == MODE_TDM:
			line += "  [%d-%d]" % [int(_arena_score[0]), int(_arena_score[1])]
			if _arena_score[killer.team] >= TDM_POINTS_TO_WIN:
				_game_over = true
	_result.events.append(line)
	_emit({"t": "kill", "killer": killer.soldier.id, "victim": victim.soldier.id, "team": killer.team,
		"headshot": headshot, "dist": dist, "assists": assisters, "saved": saved, "wipe": wipe})


func _round_winner() -> int:
	var a := _alive_count(squads[0])
	var b := _alive_count(squads[1])
	if a != b:
		return 0 if a > b else 1
	# Time expired with equal numbers: total remaining health, then a coin flip.
	var hp_a := _total_hp(squads[0])
	var hp_b := _total_hp(squads[1])
	if not is_equal_approx(hp_a, hp_b):
		return 0 if hp_a > hp_b else 1
	return _rng.randi_range(0, 1)


func _pick_mvp() -> void:
	var best := -INF
	for id in _result.box:
		var line: Dictionary = _result.box[id]
		# MVP comes from the winning side.
		if line["team"] != _result.winner_index:
			continue
		var score := MatchResult.impact(line)
		if score > best:
			best = score
			_result.mvp_id = id


# --- helpers ---------------------------------------------------------------

func _band(dist: float) -> StringName:
	if dist < SHORT_RANGE_MAX:
		return &"short"
	if dist < MEDIUM_RANGE_MAX:
		return &"medium"
	return &"long"


func _alive_count(squad: Array) -> int:
	var n := 0
	for c: Combatant in squad:
		if c.alive:
			n += 1
	return n


func _on_point_count(squad: Array) -> int:
	var n := 0
	for c: Combatant in squad:
		if c.on_point():
			n += 1
	return n


func _on_point_list(squad: Array) -> Array:
	var out: Array = []
	for c: Combatant in squad:
		if c.on_point():
			out.append(c)
	return out


func _first_alive(squad: Array) -> Combatant:
	for c: Combatant in squad:
		if c.alive:
			return c
	return null


func _total_hp(squad: Array) -> float:
	var t := 0.0
	for c: Combatant in squad:
		if c.alive:
			t += c.hp
	return t


func _avg_stat(squad: Array, stat: StringName) -> float:
	var t := 0.0
	var n := 0
	for c: Combatant in squad:
		if c.alive:
			t += c.stat(stat)
			n += 1
	return t / n if n > 0 else 0.0


func _weighted_index(weights: Array[float]) -> int:
	var total := 0.0
	for w in weights:
		total += w
	var roll := _rng.randf() * total
	for i in weights.size():
		roll -= weights[i]
		if roll <= 0.0:
			return i
	return weights.size() - 1


func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _name(c: Combatant) -> String:
	return "[%s] %s (%s)" % [_result.teams[c.team].abbrev, c.soldier.tag(), c.slot_id]


func _stamp() -> String:
	if _mode == MODE_SUDDEN_DEATH:
		return "G%d R%d %s" % [_game_number, _round_number, _fmt_time(_tick)]
	return "G%d %s" % [_game_number, _fmt_time(_tick)]


func _fmt_time(tick: int) -> String:
	return _fmt_secs(tick * TICK_SECONDS)


static func _fmt_secs(seconds: float) -> String:
	var secs := int(seconds)
	return "%d:%02d" % [secs / 60, secs % 60]
