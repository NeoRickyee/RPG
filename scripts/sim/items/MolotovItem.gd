@tool
class_name MolotovItem
extends Item
## Molotov: a `molotov_size_tiles` square of fire around the target for `molotov_duration_ticks`, thrown within
## `molotov_throw_range_tiles` with clear line of sight. What fire does is in `FireSystem`.


func can_use(sim: CombatSim, actor: Protagonist, target_cell: Vector2i) -> bool:
	if not sim.map.is_in_bounds(target_cell):
		return false
	if not Grid.within(actor.cell, target_cell, sim.balance.molotov_throw_range_tiles):
		return false
	if not Sight.has_line_of_sight(sim.map, actor.cell, target_cell, sim.balance.vision_tile_min_coverage):
		return false
	return not get_area(sim, target_cell).has(actor.cell) # He will not burn himself


func use(sim: CombatSim, _actor: Protagonist, target_cell: Vector2i) -> void:
	sim.fires.ignite(get_area(sim, target_cell), sim.balance.molotov_duration_ticks)
	sim.noise.emit(target_cell, sim.balance.molotov_noise_radius_tiles)


## On whoever holds one of them.
func default_target(sim: CombatSim) -> Vector2i:
	for held: Unit in [sim.heroine, sim.protagonist]:
		var holders: Array[Enemy] = sim.pins.holders_of(held)
		if not holders.is_empty():
			return holders[0].cell
	return Grid.NO_CELL


## Walkable cells a Molotov landing on `target_cell` would set on fire.
func get_area(sim: CombatSim, target_cell: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var half: int = sim.balance.molotov_size_tiles / 2
	for dy in range(-half, half + 1):
		for dx in range(-half, half + 1):
			var c: Vector2i = target_cell + Vector2i(dx, dy)
			if sim.map.is_walkable(c):
				cells.append(c)
	return cells
