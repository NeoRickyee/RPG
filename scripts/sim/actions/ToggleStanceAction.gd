class_name ToggleStanceAction
extends Action
## `[Q]`: switches her between `PASSIVE_FOLLOW` and `HOLD_COVER`. Free.


func get_energy_cost(_sim: CombatSim, _actor: Unit) -> int:
	return 0


func can_apply(sim: CombatSim, _actor: Unit) -> bool:
	return sim.companion.can_toggle_stance(sim.world)


func apply(sim: CombatSim, _actor: Unit) -> void:
	var heroine: Heroine = sim.heroine
	if heroine.stance == Heroine.Stance.PASSIVE_FOLLOW:
		heroine.stance = Heroine.Stance.HOLD_COVER
	else:
		heroine.stance = Heroine.Stance.PASSIVE_FOLLOW
