class_name MoveAction
extends Action
## The protagonist's step. Stepping onto the free heroine swaps cells, and when she is next to him in
## `PASSIVE_FOLLOW` she steps into the cell he leaves, so her step is part of his action (heroine.md, Stances).

var delta: Vector2i


func _init(p_delta: Vector2i) -> void:
	delta = p_delta


## Whether she steps into the cell he leaves when he steps to `his_target`: a swap when he steps onto her, or
## following when she is next to him in `PASSIVE_FOLLOW` and his step would separate them (she never teleports).
## Never while a pin or a fight holds her, or while she is collapsed.
static func heroine_joins(world: WorldView, his_target: Vector2i) -> bool:
	var map: SimGridMap = world.map
	var his_cell: Vector2i = world.protagonist.cell
	var her_cell: Vector2i = world.heroine.cell
	if world.is_heroine_anchored() or world.body.is_heroine_collapsed() or not map.can_move_between(her_cell, his_cell):
		return false
	if his_target == her_cell:
		return true
	return (
		world.heroine.stance == Heroine.Stance.PASSIVE_FOLLOW
		and Grid.is_next_to(his_cell, her_cell)
		and map.grid_distance(his_target, her_cell) > 1.05
	)


func can_apply(sim: CombatSim, actor: Unit) -> bool:
	if sim.pins.is_held(sim.protagonist) or sim.protagonist.is_downed:
		return false
	var to_cell: Vector2i = actor.cell + delta
	if not sim.map.can_move_between(actor.cell, to_cell):
		return false
	if to_cell == sim.heroine.cell:
		return heroine_joins(sim.world, to_cell)
	return not sim.world.blockers_for(actor).has(to_cell)


func apply(sim: CombatSim, actor: Unit) -> void:
	var from_cell: Vector2i = actor.cell
	var to_cell: Vector2i = from_cell + delta
	var she_joins: bool = heroine_joins(sim.world, to_cell)
	if sim.body.is_holding_close:
		sim.body.set_holding_close(false)
	sim.step_unit(actor, to_cell)
	if she_joins:
		sim.step_unit(sim.heroine, from_cell)
		sim.heroine.energy.skip_next_turn()
