class_name Action
extends RefCounted
## One thing a unit does on its turn: a step, a wait, a Dash, an attack, an item. A brain picks it (`Unit.decide`) or
## the player does (`CombatSim.perform`, where each of his actions passes one tick), and `CombatSim` checks it
## (`can_apply`, for every actor) and applies it. What the player does without a tick is an `Order`. Something new a
## unit can do is a new `Action` script.

## The actor's turn is over once this is applied (its leftover energy is dropped).
var ends_turn: bool = false
## For an AI unit it costs no energy, and the unit decides again right after it (a turn in place, an attack).
var free: bool = false


## Whether the action is possible right now. Checked for every actor before anything is spent; a refused AI action
## is a wait.
func can_apply(_sim: CombatSim, _actor: Unit) -> bool:
	return true


func apply(_sim: CombatSim, _actor: Unit) -> void:
	pass
