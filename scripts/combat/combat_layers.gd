class_name CombatLayers
extends RefCounted
## Physics layers every live-fire surface shares (projectiles, hitboxes, prop colliders). The first three keep the values
## PilotBody / PilotHitboxes already used, so nothing there moves.
##   WORLD_SOLID  floors, walls, cover: a round stops here
##   HITBOX       the bone hitboxes of everyone a rifle can see
##   SELF         the player's own hitboxes (the AI's rounds see them, his own rifle never does)
##   WORLD_SOFT   things a round passes but a body does not need to collide with (tall grass, netting); soft props that
##                also block movement (a hedge) stay on WORLD_SOLID and are soft only by CombatMaterial
##   RAGDOLL      the dead's physical bodies; no round sees them
##   BODY         a career / combine soldier's movement capsule: walls and the other capsules stop it, no round sees it
##                (his bone hitboxes take the rounds)
##   MOVE_BLOCK   the sim rect box of a procedural prop whose fitted compound (ProceduralColliders) is what rounds see:
##                capsules and bots' sight keep the rect, so a gap under a table opens no walk route

const WORLD_SOLID := 1
const HITBOX := 2
const SELF := 4
const WORLD_SOFT := 8
const RAGDOLL := 16
const BODY := 32
const MOVE_BLOCK := 64

## What a round normally sees: everything solid, soft, and everyone's hitboxes (the shooter's own are excluded by RID).
const ROUND_MASK := WORLD_SOLID | WORLD_SOFT | HITBOX | SELF
