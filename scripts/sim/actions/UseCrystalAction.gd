class_name UseCrystalAction
extends Action
## `[1]` Resonance Crystal: he hands it over (within `crystal_contact_max_distance_tiles`) or throws it (within
## `crystal_throw_range_tiles` with clear line of sight). Works while he is held. The charge flows into her mana;
## if that lifts her back to `TIER_3` she breaks a pin herself.


func can_apply(sim: CombatSim, actor: Unit) -> bool:
	var body: HeroineBody = sim.body
	if sim.protagonist.is_downed or (body.crystal_charge <= 0.0 and not body.crystal_is_contaminated):
		return false
	var her_cell: Vector2i = sim.heroine.cell
	if Grid.within(actor.cell, her_cell, sim.balance.crystal_contact_max_distance_tiles):
		return true
	return (
		Grid.within(actor.cell, her_cell, sim.balance.crystal_throw_range_tiles)
		and sim.map.has_line_of_sight(actor.cell, her_cell, actor.is_crouching, sim.heroine.is_crouching)
	)


func apply(sim: CombatSim, _actor: Unit) -> void:
	if sim.body.try_absorb_crystal(0.0):
		sim.try_self_unpin_now()
