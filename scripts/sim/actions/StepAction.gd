class_name StepAction
extends Action
## One step onto a neighbouring cell, through `CombatSim.move_unit`.

var to_cell: Vector2i
## The heroine walks out of her fight (used to leave fire); the fighters go back to chasing her.
var leaves_fight: bool = false


func _init(p_to_cell: Vector2i, p_leaves_fight: bool = false, p_ends_turn: bool = false) -> void:
	to_cell = p_to_cell
	leaves_fight = p_leaves_fight
	ends_turn = p_ends_turn


func apply(sim: CombatSim, actor: Unit) -> void:
	if leaves_fight:
		sim.break_off_fights()
	sim.move_unit(actor, to_cell)
