class_name PropSpec
extends RefCounted
## What the sim and the arena expect of every prop kind: how an imported model is fitted to the sim footprint.
## Heights mirror the procedural props in Arena3DProps (the sim only knows tall / cover / fence, see ArenaMap.KINDS).
##
## MODEL CONTRACT (what PropModel expects of an asset, anything else is normalised by PropModel):
##   +Y up, +X along the long side, +Z across it ("front" of stands, dugouts, stalls, cabanas is +Z),
##   origin at the middle of the bottom. Units: metres, at the kind's typical size (see TYPICAL below).

## How a model is fitted to the sim rect (length L along the long side, width W across it).
enum Fit {
	STRETCH,   ## scale X to L and Z to W; height = spec height (or the model's own height scaled by the XZ mean)
	UNIFORM,   ## one scale so the model fits inside L x W (trees, single drums); height follows the scale
	TILE_X,    ## repeat the model n times along X, each stretched to L/n (walls, fences, hedges, barriers)
	GRID,      ## the model at its true size, repeated in up to 2 rows along Z, as many columns as fit along X and
			   ## as many layers as reach the height (one uniform scale, close to 1, so the top meets it); alternate
			   ## copies turned 180 degrees. For clusters Meshy makes as a single row (drums; stacked into walls).
}

## Height in metres of the prop's top for a given rect. -1 means "keep the model's own height".
## Taken from Arena3DProps (tall blockers 3-3.6 m, low cover up to ~1.5 m, fences 1.2 m).
const HEIGHT := {
	&"wall": 3.25, &"pillar": 3.55, &"container": 2.6, &"bleachers": 3.0, &"tree": 4.3, &"hedge": 2.2,
	&"car": 1.34, &"truck": 2.1, &"bus": 2.1, &"dumpster": 1.25, &"barrels": 1.0, &"sandbags": 1.1,
	&"barrier": 1.15, &"stall": 2.4, &"crate": 1.25, &"planter": 1.25, &"dugout": 1.6, &"boat": 2.0,
	&"cabana": 3.3, &"hay": 1.9, &"table": 0.86, &"fence": 1.25,
}
## Default fit per kind.
const FIT := {
	&"wall": Fit.TILE_X, &"fence": Fit.TILE_X, &"hedge": Fit.TILE_X, &"barrier": Fit.TILE_X, &"sandbags": Fit.TILE_X,
	&"tree": Fit.UNIFORM, &"pillar": Fit.UNIFORM, &"hay": Fit.UNIFORM,
}
## Kinds that are floor decals or water: never swapped for a model, always drawn by the arena.
const DECALS: Array[StringName] = [&"pad", &"grass", &"boards", &"dirt", &"water"]


static func fit_of(kind: StringName) -> int:
	return FIT.get(kind, Fit.STRETCH)


static func height_of(kind: StringName) -> float:
	return HEIGHT.get(kind, -1.0)
