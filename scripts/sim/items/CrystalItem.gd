@tool
class_name CrystalItem
extends Item
## Resonance Crystal: he hands it over (within `crystal_contact_max_distance_tiles`) or throws it (within
## `crystal_throw_range_tiles` with clear line of sight). Its charge (`Inventory.crystal_charge`) flows into her
## mana and frees her from every hold on her (`PinSystem.free_with_crystal`). A clean charge lands first, so she is up
## to react once free; a contaminated one frees her first, so a Peak from its instability hits nobody (mana.md). He
## keeps the empty crystal.


func can_use(sim: CombatSim, actor: Protagonist, _target_cell: Vector2i) -> bool:
	if not actor.inventory.is_crystal_loaded():
		return false
	var her_cell: Vector2i = sim.heroine.cell
	if Grid.within(actor.cell, her_cell, sim.balance.crystal_contact_max_distance_tiles):
		return true
	return (
		Grid.within(actor.cell, her_cell, sim.balance.crystal_throw_range_tiles)
		and Sight.has_line_of_sight(sim.map, actor.cell, her_cell, sim.balance.vision_tile_min_coverage)
	)


func use(sim: CombatSim, actor: Protagonist, _target_cell: Vector2i) -> void:
	var inventory: Inventory = actor.inventory
	var contaminated: bool = inventory.crystal_is_contaminated
	if contaminated:
		sim.pins.free_with_crystal(sim.heroine, sim.balance.contaminated_crystal_unpin_damage)
	sim.body.absorb_crystal(inventory.crystal_charge, contaminated)
	if not contaminated:
		sim.pins.free_with_crystal(sim.heroine, sim.balance.crystal_unpin_damage)
	inventory.empty_crystal()


func default_target(sim: CombatSim) -> Vector2i:
	return sim.heroine.cell
