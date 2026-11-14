class_name ThrowMolotovAction
extends Action
## Molotov: a `molotov_size_tiles` square of fire around `target_cell` for `molotov_duration_ticks`, thrown within
## `molotov_throw_range_tiles` with clear line of sight. What fire does is in `CombatSim` (`ignite`, `_burn_fires`).

var target_cell: Vector2i


func _init(p_target_cell: Vector2i) -> void:
	target_cell = p_target_cell


func can_apply(sim: CombatSim, actor: Unit) -> bool:
	if sim.protagonist.is_downed or sim.molotov_count <= 0 or not sim.map.is_in_bounds(target_cell):
		return false
	if not Grid.within(actor.cell, target_cell, sim.balance.molotov_throw_range_tiles):
		return false
	if not sim.map.has_line_of_sight(actor.cell, target_cell, false, false):
		return false
	return not sim.get_molotov_area(target_cell).has(actor.cell) # He will not burn himself


func apply(sim: CombatSim, _actor: Unit) -> void:
	sim.molotov_count -= 1
	sim.ignite(sim.get_molotov_area(target_cell), sim.balance.molotov_duration_ticks)
