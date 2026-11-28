class_name StepAction
extends Action
## One step onto a neighbouring cell, through `CombatSim.move_unit`.

var to_cell: Vector2i
## The unit walks out of the fight it is in (used to leave fire). `to_cell` may be its own cell when it has
## nowhere to go.
var leaves_fight: bool = false


func _init(p_to_cell: Vector2i, p_leaves_fight: bool = false, p_ends_turn: bool = false) -> void:
	to_cell = p_to_cell
	leaves_fight = p_leaves_fight
	ends_turn = p_ends_turn


func apply(sim: CombatSim, actor: Unit) -> void:
	if leaves_fight:
		sim.fights.leave(actor)
	sim.move_unit(actor, to_cell)
