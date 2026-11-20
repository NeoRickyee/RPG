class_name DashStrikeAction
extends Action
## `[F]`: the player orders a Dash-Strike on the first valid target. Strictly a Dash, then a strike: she lands on
## the tile next to it that `CompanionController.dash_strike_landing` picks, turns to face it, and strikes for
## `assassination_damage`. A strong enemy that survives is now fighting her.


func can_apply(sim: CombatSim, _actor: Unit) -> bool:
	return sim.find_dash_target() != null


func apply(sim: CombatSim, _actor: Unit) -> void:
	var heroine: Heroine = sim.heroine
	var target: Enemy = sim.find_dash_target()
	var landing: Vector2i = sim.companion.dash_strike_landing(sim.world, target)
	sim.companion.pay_for_dash(sim.world)
	sim.place_unit(heroine, landing)
	heroine.face_toward_cell(target.cell)
	if not sim.damage_enemy(target, sim.balance.assassination_damage, heroine):
		sim.start_fight(target)
	# The dash is her turn on this tick: she does not also walk.
	heroine.energy.skip_next_turn()
