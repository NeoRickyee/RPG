class_name FreeFromTrapOrder
extends Order
## He frees her from a room trap from next to her, at once (combat.md, Room traps). Only the trap's hold ends: an enemy
## holding her as well keeps its hold.


func can_apply(sim: CombatSim, _actor: Unit) -> bool:
	var him: Protagonist = sim.protagonist
	return (
		not him.is_downed
		and not sim.pins.is_held(him)
		and him.is_next_to(sim.heroine)
		and sim.pins.is_held_by_trap(sim.heroine)
	)


func apply(sim: CombatSim, _actor: Unit) -> void:
	for hold in sim.pins.holds_on(sim.heroine):
		if hold.trap != null:
			sim.pins.release(hold, PinSystem.Resolution.FREED_BY_HIM)
