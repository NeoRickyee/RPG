class_name AimDashOrder
extends Order
## `[Tab]` (heroine.md, the `[F]` mark): aims `[F]` at the next enemy she could Dash-Strike
## (`CombatSim.cycle_dash_target`). Valid while there is one.


func can_apply(sim: CombatSim, _actor: Unit) -> bool:
	return sim.get_dash_target() != null


func apply(sim: CombatSim, _actor: Unit) -> void:
	sim.cycle_dash_target()
