class_name MoveAction
extends Action
## The protagonist's step. Stepping onto the free heroine swaps cells, and when she is next to him in
## `PASSIVE_FOLLOW` she steps into the cell he leaves, so her step is part of his action.

var delta: Vector2i


func _init(p_delta: Vector2i) -> void:
	delta = p_delta


## Walking or crouching speed (`protagonist_walk_energy_cost`, `protagonist_crouch_energy_cost`).
func get_energy_cost(sim: CombatSim, actor: Unit) -> int:
	return actor.get_action_energy_cost(sim.balance)


func can_apply(sim: CombatSim, actor: Unit) -> bool:
	if sim.pins.is_protagonist_restrained() or sim.protagonist.is_downed:
		return false
	var to_cell: Vector2i = actor.cell + delta
	if not sim.map.can_move_between(actor.cell, to_cell):
		return false
	if to_cell == sim.heroine.cell:
		return sim.companion.joins_protagonist_step(sim.world, to_cell)
	return not sim.world.blockers_for(actor).has(to_cell)


func apply(sim: CombatSim, actor: Unit) -> void:
	var from_cell: Vector2i = actor.cell
	var to_cell: Vector2i = from_cell + delta
	var heroine_joins: bool = sim.companion.joins_protagonist_step(sim.world, to_cell)
	if sim.body.is_holding_close:
		sim.body.set_holding_close(false)
	actor.facing = Vector2(delta)
	sim.place_unit(actor, to_cell)
	if heroine_joins:
		sim.heroine.face_toward_cell(from_cell)
		sim.place_unit(sim.heroine, from_cell)
		sim.heroine.energy.wait_for(actor.energy, sim.balance.base_tick_energy_threshold)
