class_name StepAction
extends Action
## One step onto a neighbouring cell, through `CombatSim.move_unit`.

var to_cell: Vector2i
## The unit walks out of the fight it is in (used to leave fire). `to_cell` may be its own cell when it has
## nowhere to go.
var leaves_fight: bool = false
## The tile an enemy running out of fire heads for, posted on its squad blackboard (`KEY_FIRE_ESCAPE_TARGET`).
var escape_to: Vector2i = Grid.NO_CELL


func _init(
	p_to_cell: Vector2i, p_leaves_fight: bool = false, p_ends_turn: bool = false, p_escape_to: Vector2i = Grid.NO_CELL
) -> void:
	to_cell = p_to_cell
	leaves_fight = p_leaves_fight
	ends_turn = p_ends_turn
	escape_to = p_escape_to


## Her steps are counted (`Heroine.steps_this_tick`), so her follow step knows which step of the tick it plans.
func apply(sim: CombatSim, actor: Unit) -> void:
	if leaves_fight:
		sim.fights.leave(actor)
	if escape_to != Grid.NO_CELL and actor is Enemy and (actor as Enemy).blackboard != null:
		(actor as Enemy).blackboard.post(actor.id, SquadBlackboard.KEY_FIRE_ESCAPE_TARGET, escape_to)
	if sim.move_unit(actor, to_cell) and actor == sim.heroine:
		sim.heroine.steps_this_tick += 1
