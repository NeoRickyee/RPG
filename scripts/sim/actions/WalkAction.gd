class_name WalkAction
extends Action
## An enemy's step toward `target`, or out of the fire. It names where the enemy wants to go; which tile it steps
## onto is chosen together with every other enemy's step of the same round (`EnemyMoves`), so no outcome depends on
## the order of the enemy list.

## The tile it heads for. When a unit that is not walking this round stands on it, the enemy heads for the tiles
## next to that unit instead (chasers surround their target).
var target: Vector2i = Grid.NO_CELL
## It runs for the nearest tile that does not burn, leaving the fight it is in (`target` is unused).
var out_of_fire: bool = false
## It chases her: his tile is not in its way, and stepping onto it shoves him aside.
var passes_him: bool = false
## Of the steps that bring it equally close, it takes one after which this tile is in its cone (a chaser keeping
## its target in view, stealth.md Detection). `Grid.NO_CELL` for no preference.
var watch_cell: Vector2i = Grid.NO_CELL


func _init(p_target: Vector2i = Grid.NO_CELL, p_passes_him: bool = false, p_watch_cell: Vector2i = Grid.NO_CELL) -> void:
	target = p_target
	passes_him = p_passes_him
	watch_cell = p_watch_cell


static func out_of_the_fire() -> WalkAction:
	var walk := WalkAction.new()
	walk.out_of_fire = true
	return walk


## Applied on its own (outside the enemy pass), it is a round with one walker.
func apply(sim: CombatSim, actor: Unit) -> void:
	sim.enemy_moves.walk_alone(actor as Enemy, self)
