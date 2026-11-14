class_name DashStrikeAction
extends Action
## `[F]`: the player orders a Dash-Strike onto the first valid target for `assassination_damage`. If the target
## drops, she lands on its cell; a strong enemy that survives is now fighting her and she lands next to it.


func can_apply(sim: CombatSim, _actor: Unit) -> bool:
	return not sim.pins.is_heroine_pinned() and sim.find_dash_target() != null


func apply(sim: CombatSim, actor: Unit) -> void:
	var heroine: Heroine = sim.heroine
	var target: Enemy = sim.find_dash_target()
	sim.companion.pay_for_dash(sim.world)
	heroine.face_cell(target.cell)
	var landing: Vector2i = target.cell
	if not sim.damage_enemy(target, sim.balance.assassination_damage, heroine):
		landing = sim.landing_next_to(target.cell)
		sim.start_fight(target)
	sim.place_unit(heroine, landing)
	# The dash is her turn: she does not also walk until he can act again.
	heroine.energy.wait_for(actor.energy, sim.balance.base_tick_energy_threshold)
