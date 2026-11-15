@tool
class_name CrystalItem
extends Item
## Resonance Crystal: he hands it over (within `crystal_contact_max_distance_tiles`) or throws it (within
## `crystal_throw_range_tiles` with clear line of sight). Its charge (`Inventory.crystal_charge`) flows into her
## mana; if that lifts her back to `TIER_3` she breaks a pin herself. He keeps the empty crystal.


func can_use(sim: CombatSim, actor: Protagonist, _target_cell: Vector2i) -> bool:
	if not actor.inventory.is_crystal_loaded():
		return false
	var her_cell: Vector2i = sim.heroine.cell
	if Grid.within(actor.cell, her_cell, sim.balance.crystal_contact_max_distance_tiles):
		return true
	return (
		Grid.within(actor.cell, her_cell, sim.balance.crystal_throw_range_tiles)
		and Sight.has_line_of_sight(sim.map, actor.cell, her_cell, actor.is_crouching, sim.heroine.is_crouching)
	)


func use(sim: CombatSim, actor: Protagonist, _target_cell: Vector2i) -> void:
	var inventory: Inventory = actor.inventory
	sim.body.absorb_crystal(inventory.crystal_charge, inventory.crystal_is_contaminated)
	inventory.empty_crystal()
	sim.try_self_unpin_now()


func default_target(sim: CombatSim) -> Vector2i:
	return sim.heroine.cell
