class_name Brain
extends RefCounted
## What an AI unit does: its next action and its pace. One per unit (`Unit.brain`); the unit keeps its own body,
## memory and state. A kind of enemy names its brain in its `EnemyType` (`EnemyBrain`); her brain is
## `CompanionController`. Deciding changes nothing; the hooks below are told what happened.


## The unit's next action, or null to do nothing and keep its energy. Changes nothing.
func decide(_unit: Unit, _world: WorldView) -> Action:
	return null


## Energy one action costs it now (its speed).
func pace(_unit: Unit, world: WorldView) -> int:
	return world.balance.pace.base_tick_energy_threshold


## What it does instead of a step it cannot take (already where it is going, or blocked): a free turn, or null.
func idle_action(_unit: Unit, _world: WorldView) -> Action:
	return null


## It stepped from `from_cell` onto the tile it stands on now.
func stepped(_unit: Unit, _from_cell: Vector2i) -> void:
	pass


## At the end of the enemy pass: whether it was blocked this tick and could not move at all (`EnemyMoves`).
func note_blocked(_unit: Unit, _world: WorldView, _was_blocked: bool) -> void:
	pass
