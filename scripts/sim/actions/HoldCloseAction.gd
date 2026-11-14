class_name HoldCloseAction
extends Action
## `[Hold Close]` on or off. Free. Turning it on needs the pair close together and next to cover
## (`CompanionController.can_hold_close`); otherwise it stays off.

var enabled: bool


func _init(p_enabled: bool) -> void:
	enabled = p_enabled


func get_energy_cost(_sim: CombatSim, _actor: Unit) -> int:
	return 0


func can_apply(sim: CombatSim, _actor: Unit) -> bool:
	return not sim.pins.is_heroine_pinned() and not sim.protagonist.is_downed


func apply(sim: CombatSim, _actor: Unit) -> void:
	sim.body.set_holding_close(enabled and sim.companion.can_hold_close(sim.world))
