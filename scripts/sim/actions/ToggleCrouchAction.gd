class_name ToggleCrouchAction
extends Action
## `[Ctrl / C]`: both crouch or both stand. Free. Crouching keeps the standing aura radius.


func get_energy_cost(_sim: CombatSim, _actor: Unit) -> int:
	return 0


func apply(sim: CombatSim, actor: Unit) -> void:
	actor.is_crouching = not actor.is_crouching
	sim.heroine.is_crouching = actor.is_crouching
