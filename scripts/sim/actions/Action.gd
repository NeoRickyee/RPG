class_name Action
extends RefCounted
## One thing a unit does: a step, a wait, an item, an order. A brain picks it (`Unit.decide`) or the player does
## (`CombatSim.perform`), and `CombatSim` applies it. Something new a unit can do is a new `Action` script.

## The actor's turn is over once this is applied (its leftover energy is dropped).
var ends_turn: bool = false
## For the protagonist: the action passes one tick (`CombatSim.perform`); false for a free order. AI units pay
## their state's cost per action instead (`Unit.get_action_energy_cost`).
var takes_a_tick: bool = true


## Whether the action is possible right now. Checked for player actions before anything is spent.
func can_apply(_sim: CombatSim, _actor: Unit) -> bool:
	return true


func apply(_sim: CombatSim, _actor: Unit) -> void:
	pass
