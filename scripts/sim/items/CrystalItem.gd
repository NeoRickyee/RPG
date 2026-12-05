@tool
class_name CrystalItem
extends Item
## Resonance Crystal: he hands it over (within `hand_off_range_tiles`) or throws it (within `throw_range_tiles`
## with clear line of sight). Its charge (`Inventory.crystal_charge`) flows into her
## mana and frees her from every hold on her (`PinSystem.free_with_crystal`). A clean charge lands first, so she is up
## to react once free; a contaminated one frees her first, so a Peak from its instability hits nobody (mana.md). He
## keeps the empty crystal.

@export var hand_off_range_tiles: float = 2.0
@export var throw_range_tiles: float = 4.0
## Damage its release deals to every enemy holding her.
@export var unpin_damage: float = 40.0
## The same for a contaminated charge, more than a boss takes from her Peak.
@export var contaminated_unpin_damage: float = 70.0


func can_use(sim: CombatSim, actor: Protagonist, _target_cell: Vector2i) -> bool:
	if not actor.inventory.is_crystal_loaded():
		return false
	var her_cell: Vector2i = sim.heroine.cell
	if Grid.within(actor.cell, her_cell, hand_off_range_tiles):
		return true
	return (
		Grid.within(actor.cell, her_cell, throw_range_tiles)
		and Sight.has_line_of_sight(sim.map, actor.cell, her_cell, sim.balance.vision_tile_min_coverage)
	)


func use(sim: CombatSim, actor: Protagonist, _target_cell: Vector2i) -> void:
	var inventory: Inventory = actor.inventory
	var contaminated: bool = inventory.crystal_is_contaminated
	if contaminated:
		sim.pins.free_with_crystal(sim.heroine, contaminated_unpin_damage)
	sim.body.absorb_crystal(inventory.crystal_charge, contaminated)
	if not contaminated:
		sim.pins.free_with_crystal(sim.heroine, unpin_damage)
	inventory.empty_crystal()


func default_target(sim: CombatSim) -> Vector2i:
	return sim.heroine.cell
