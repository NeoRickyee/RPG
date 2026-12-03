class_name DashStrikeAction
extends Action
## `[F]`: the player orders a Dash-Strike on the first valid target. Strictly a Dash, then a strike: she Dashes
## (`DashAction`) to the tile next to it that `CompanionController.dash_strike_landing` picks, facing it, and strikes
## (`FightSystem.strike`: `assassination_damage`, the target being unaware of her). A strong enemy that survives fights
## her. A Dash that Peaks her drops the strike.


func can_apply(sim: CombatSim, _actor: Unit) -> bool:
	return sim.find_dash_target() != null


func apply(sim: CombatSim, _actor: Unit) -> void:
	var heroine: Heroine = sim.heroine
	var target: Enemy = sim.find_dash_target()
	var landing: Vector2i = sim.companion.dash_strike_landing(sim.world, target)
	# The dash is her turn on this tick: she does not also walk.
	heroine.energy.skip_next_turn()
	var dash := DashAction.new(landing, Vector2(target.cell - landing))
	dash.apply(sim, heroine)
	if dash.peaked:
		return
	sim.fights.strike(target)
	if target.is_active():
		sim.fights.start(target)
