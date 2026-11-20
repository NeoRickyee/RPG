class_name Unit
extends RefCounted
## A character on the combat grid. Owns its cell, facing and action energy.

## Where a tile is relative to a unit's facing (`side_of`).
enum Side {
	NONE = 0, ## Not one of the 4 tiles that share an edge with its cell
	FRONT = 1,
	SIDE = 2,
	BACK = 3,
}

var cell: Vector2i = Vector2i.ZERO
var facing: Vector2 = Vector2.RIGHT
var energy: ActionEnergy = ActionEnergy.new()


func _init(p_cell: Vector2i = Vector2i.ZERO, p_facing: Vector2 = Vector2.RIGHT) -> void:
	cell = p_cell
	facing = p_facing


## Energy one action costs in the unit's current state (its speed).
func get_action_energy_cost(world: WorldView) -> int:
	return world.balance.base_tick_energy_threshold


## What the unit does with its next action, or null to do nothing and keep its energy.
func decide(_world: WorldView) -> Action:
	return null


## Which side of this unit `other_cell` is on, from its facing snapped to the nearest cardinal: the tile ahead is
## `FRONT`, the one behind `BACK`, the two beside `SIDE`. `NONE` for a tile that shares no edge with its cell.
func side_of(other_cell: Vector2i) -> Unit.Side:
	if not Grid.is_next_to(cell, other_cell):
		return Unit.Side.NONE
	var ahead := Vector2i(snap_cardinal(facing))
	var offset: Vector2i = other_cell - cell
	if offset == ahead:
		return Unit.Side.FRONT
	if offset == -ahead:
		return Unit.Side.BACK
	return Unit.Side.SIDE


## Walks onto the neighbouring `to_cell`, facing the step.
func step_to(to_cell: Vector2i) -> void:
	face_toward_cell(to_cell)
	cell = to_cell


## Turns to the cardinal direction of `target` (unchanged when `target` is this cell).
func face_toward_cell(target: Vector2i) -> void:
	var dir := Vector2(target - cell)
	if dir.length_squared() > 0.01:
		facing = snap_cardinal(dir)


static func snap_cardinal(dir: Vector2) -> Vector2:
	if absf(dir.x) >= absf(dir.y):
		return Vector2.RIGHT if dir.x >= 0.0 else Vector2.LEFT
	return Vector2.DOWN if dir.y >= 0.0 else Vector2.UP
