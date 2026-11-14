class_name ReviveAction
extends Action
## The heroine brings the downed protagonist back for `protagonist_revive_mana_cost`.


func _init() -> void:
	ends_turn = true


func apply(sim: CombatSim, actor: Unit) -> void:
	(actor as Heroine).face_cell(sim.protagonist.cell)
	sim.body.spend_mana(sim.balance.protagonist_revive_mana_cost)
	sim.protagonist.is_downed = false
	sim.log.add(CombatEvents.ProtagonistRevived.new())
