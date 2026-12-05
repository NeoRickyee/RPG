@tool
class_name MolotovItem
extends Item
## Molotov: a `size_tiles` square of fire around the target for `duration_ticks`, thrown within `throw_range_tiles`
## with clear line of sight. The fire carries this item's numbers; what fire does is in `FireSystem`.

@export var throw_range_tiles: float = 6.0
@export var size_tiles: int = 3 ## A 3x3 area (1 tile around the impact)
@export var duration_ticks: int = 8
@export var noise_radius_tiles: float = 5.0 ## The impact (stealth.md, Noise)
@export var fire_damage_per_tick: float = 8.0 ## To each enemy on a burning tile, every tick
@export var heroine_shield_mana_cost: float = 15.0 ## spend_mana when the impact reaches her
@export var heroine_burn_mana_per_tick: float = 4.0 ## spend_mana each tick she stands on a burning tile


func can_use(sim: CombatSim, actor: Protagonist, target_cell: Vector2i) -> bool:
	if not sim.map.is_in_bounds(target_cell):
		return false
	if not Grid.within(actor.cell, target_cell, throw_range_tiles):
		return false
	if not Sight.has_line_of_sight(sim.map, actor.cell, target_cell, sim.balance.vision_tile_min_coverage):
		return false
	return not get_area(sim, target_cell).has(actor.cell) # He will not burn himself


func use(sim: CombatSim, _actor: Protagonist, target_cell: Vector2i) -> void:
	var zone := FireSystem.Zone.new(get_area(sim, target_cell), duration_ticks)
	zone.damage_per_tick = fire_damage_per_tick
	zone.heroine_impact_mana_cost = heroine_shield_mana_cost
	zone.heroine_burn_mana_per_tick = heroine_burn_mana_per_tick
	sim.fires.ignite(zone)
	sim.noise.emit(target_cell, noise_radius_tiles)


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
	var half: int = size_tiles / 2
	for dy in range(-half, half + 1):
		for dx in range(-half, half + 1):
			var c: Vector2i = target_cell + Vector2i(dx, dy)
			if sim.map.is_walkable(c):
				cells.append(c)
	return cells
