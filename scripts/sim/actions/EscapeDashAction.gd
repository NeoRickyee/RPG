class_name EscapeDashAction
extends Action
## Right after a self-unpin: the heroine turns, or dashes to `to_cell` and turns, so that every engaged enemy
## is in front of her (`CompanionController.plan_escape_dash`). A dash pays the normal Dash cost.

var to_cell: Vector2i
var facing: Vector2


func _init(p_to_cell: Vector2i, p_facing: Vector2) -> void:
	to_cell = p_to_cell
	facing = p_facing


func apply(sim: CombatSim, actor: Unit) -> void:
	actor.turn_to(facing)
	if to_cell == actor.cell:
		return # Turning is enough; no dash needed
	sim.companion.pay_for_dash(sim.world)
	sim.place_unit(actor, to_cell)
	sim.fights.break_off()
